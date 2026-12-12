import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
    static targets = ["count", "quantity"]
    static values  = { base: Number }

    // Opens at what the recipe makes; the +/- buttons scale from there. Also
    // runs when the count is re-rendered after the recipe's servings are
    // edited (recipes/_servings_scaler), which makes that the new base.
    countTargetConnected(element) {
        const wasScaled = this.current && this.current !== this.baseValue
        this.baseValue = parseInt(element.textContent, 10)
        this.current   = this.baseValue
        if (wasScaled) this.update()
    }

    // Back to the recipe's own amounts — on entering edit mode, where the
    // quantities being edited are the recipe's, not a scaled copy.
    reset() {
        if (!this.hasCountTarget || this.current === this.baseValue) return

        this.current = this.baseValue
        this.update()
    }

    // A row re-rendered mid-scale (e.g. after an inline quantity edit) comes
    // back at its base quantity — rescale it so the column stays consistent.
    quantityTargetConnected(element) {
        if (!this.current || this.current === this.baseValue) return

        const base = parseFloat(element.dataset.baseQuantity)
        element.textContent = this.formatQuantity(base * (this.current / this.baseValue))
    }

    increment() {
        this.current += 1
        this.update()
    }

    decrement() {
        if (this.current <= 1) return
        this.current -= 1
        this.update()
    }

    update() {
        this.countTarget.textContent = this.current
        const multiplier = this.current / this.baseValue

        this.quantityTargets.forEach(el => {
            const base = parseFloat(el.dataset.baseQuantity)
            el.textContent = this.formatQuantity(base * multiplier, multiplier !== 1)
        })
    }

    // Kitchen fractions, as KitchenFraction (app/models) works them out and
    // RecipeIngredientsHelper#display_quantity renders them: a whole number
    // plus the simplest fraction that fits, halves down to eighths — never
    // rounding a positive amount away to nothing. At the recipe's own size
    // an amount that isn't one (saved before rounding) keeps its two
    // decimals, as the page first showed it. A line with no amount stays
    // blank.
    formatQuantity(n, scaled = true) {
        if (!Number.isFinite(n)) return ""

        const whole = Math.floor(n)
        let best = { numerator: 0, denominator: 1 }
        let bestDistance = Infinity
        // Simplest denominators first, so a tie goes to the simpler fraction.
        for (let denominator = 1; denominator <= 8; denominator++) {
            for (let numerator = 0; numerator <= denominator; numerator++) {
                const distance = Math.abs(n - whole - numerator / denominator)
                if (distance < bestDistance - 1e-9) {
                    best = { numerator, denominator }
                    bestDistance = distance
                }
            }
        }

        if (!scaled && bestDistance >= 0.005) return parseFloat(n.toFixed(2)).toString()
        if (n > 0 && whole === 0 && best.numerator === 0) best = { numerator: 1, denominator: 8 }
        if (best.numerator === 0) return whole.toString()
        if (best.numerator === best.denominator) return (whole + 1).toString()

        const glyphs = {
            "1/2": "½", "1/3": "⅓", "2/3": "⅔", "1/4": "¼", "3/4": "¾", "1/5": "⅕", "2/5": "⅖", "3/5": "⅗",
            "4/5": "⅘", "1/6": "⅙", "5/6": "⅚", "1/7": "⅐", "1/8": "⅛", "3/8": "⅜", "5/8": "⅝", "7/8": "⅞"
        }
        const key = `${best.numerator}/${best.denominator}`
        const part = glyphs[key] || key
        return whole === 0 ? part : `${whole} ${part}`
    }
}
