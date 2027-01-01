import { Controller } from "@hotwired/stimulus"
import { Chart, registerables } from "chart.js"

// stimulus-chartjs already registers these on boot; registering again is a
// no-op, but we guard so this controller is self-sufficient if loaded alone.
if (!Chart.registry.controllers.get("bar")) {
    Chart.register(...registerables)
}

// The top and bottom of a run of rows, in pixels.
function rowEdges(chart, first, last) {
    const { chartArea, scales } = chart
    const half = (chartArea.bottom - chartArea.top) / chart.data.labels.length / 2
    return [scales.y.getPixelForValue(first) - half, scales.y.getPixelForValue(last) + half]
}

// Marks the time set aside for the week: a dashed line at that many hours
// down each group's rows, with anything past it shaded — so the limit is plain,
// and a plan that runs over shows how far.
const budgetLine = {
    id: "budgetLine",
    beforeDatasetsDraw(chart, _args, opts) {
        const { ctx, chartArea } = chart
        ctx.save()
        ctx.fillStyle = opts.overflow
        opts.groups.forEach((group) => {
            const x = chart.scales.x.getPixelForValue(group.hours)
            const [top, bottom] = rowEdges(chart, group.first, group.last)
            ctx.fillRect(x, top, chartArea.right - x, bottom - top)
        })
        ctx.restore()
    },
    afterDatasetsDraw(chart, _args, opts) {
        const { ctx } = chart
        ctx.save()
        ctx.setLineDash([4, 4])
        ctx.lineWidth = 1.5
        ctx.strokeStyle = opts.color
        opts.groups.forEach((group) => {
            const x = chart.scales.x.getPixelForValue(group.hours)
            const [top, bottom] = rowEdges(chart, group.first, group.last)
            ctx.beginPath()
            ctx.moveTo(x, top)
            ctx.lineTo(x, bottom)
            ctx.stroke()
        })
        ctx.restore()
    }
}

// Each group's heading row: its numbers beside the name (which is the row's
// label), clear of the hour lines, and a hairline between it and the group
// above.
const groupHeadings = {
    id: "groupHeadings",
    beforeDatasetsDraw(chart, _args, opts) {
        const { ctx, chartArea } = chart
        ctx.save()
        ctx.font = `600 11px ${Chart.defaults.font.family}`
        ctx.textBaseline = "middle"
        opts.headings.forEach(({ index, numbers, over }) => {
            const [top, bottom] = rowEdges(chart, index, index)
            ctx.clearRect(chartArea.left - 1, top, chart.width - chartArea.left + 1, bottom - top)
            if (index > 0) {
                ctx.fillStyle = opts.hairline
                ctx.fillRect(0, Math.round(top), chart.width, 1)
            }
            ctx.fillStyle = over ? opts.over : opts.color
            // The width keeps long numbers from running off a phone's chart.
            ctx.fillText(numbers, chartArea.left, (top + bottom) / 2, chart.width - chartArea.left)
        })
        ctx.restore()
    }
}

// Whole hours across the top, spaced out so a big week doesn't crowd them.
function hourStep(max) {
    if (max <= 12) return 1
    if (max <= 30) return 2
    if (max <= 60) return 5
    return 10
}

// A row's label, shortened to 28 characters, or fewer where that's more than
// the half of the chart that labels can take up.
function rowLabel(chart, { title, heading }) {
    const { ctx } = chart
    ctx.save()
    ctx.font = `${heading ? "700" : "normal"} 12px ${Chart.defaults.font.family}`
    let label = title.length > 28 ? `${title.slice(0, 27)}…` : title
    for (let length = Math.min(title.length, 27) - 1; length > 0 && ctx.measureText(label).width > chart.width / 2 - 16; length--) {
        label = `${title.slice(0, length)}…`
    }
    ctx.restore()
    return label
}

export default class extends Controller {
    static targets = ["canvas"]
    static values  = { data: Object }

    connect() {
        this.render()
    }

    disconnect() {
        this.chart?.destroy()
        this.chart = null
    }

    // Also run when a morphing page refresh (e.g. after the time budget
    // changes) reaches the canvas: that blanks it without reconnecting,
    // whether or not there's new data.
    render() {
        const g = this.dataValue
        const dark = document.documentElement.classList.contains("dark")

        const grid = dark ? "rgba(255,255,255,0.08)" : "rgba(0,0,0,0.07)"
        const axis = dark ? "#9aa088" : "#5b6450"
        const heading = dark ? "#e8ede3" : "#2f3529"
        const line = dark ? "#e0a493" : "#c0705a"
        const overflow = dark ? "rgba(211,154,134,0.14)" : "rgba(211,154,134,0.16)"

        // A named group starts with a row for its heading.
        const rows = []
        const groups = []
        const headings = []
        for (const group of g.groups || []) {
            if (group.name) {
                headings.push({ index: rows.length, numbers: group.numbers, over: group.over })
                rows.push({ title: group.name, heading: true })
            }
            if (group.rows.length === 0) continue
            groups.push({
                hours: group.budget_hours,
                first: rows.length,
                last: rows.length + group.rows.length - 1
            })
            rows.push(...group.rows)
        }
        // A little room at the end, so neither the time set aside nor the last
        // to-do sits on the chart's edge: five minutes, or 5% of a longer week.
        const end = g.max_hours || 0
        const max = Math.max(end + Math.max(5 / 60, end * 0.05), 1)
        // A to-do with no estimate still gets a sliver, so it isn't missing.
        const sliver = max / 100

        const data = {
            labels: rows.map((r) => r.title),
            datasets: [
                {
                    data: rows.map((r) => (r.heading ? null : [r.start, Math.max(r.end, r.start + sliver)])),
                    backgroundColor: rows.map((r) => r.color),
                    borderColor: rows.map((r) => (r.over ? line : r.color)),
                    borderWidth: rows.map((r) => (r.over ? 1.5 : 0)),
                    borderRadius: 4,
                    borderSkipped: false,
                    barThickness: 18,
                    maxBarThickness: 22
                }
            ]
        }

        const options = {
            indexAxis: "y",
            responsive: true,
            maintainAspectRatio: false,
            layout: { padding: { top: 4, right: 8, bottom: 0, left: 0 } },
            scales: {
                x: {
                    position: "top",
                    min: 0,
                    max: max,
                    offset: false,
                    grid: { color: grid, drawTicks: false },
                    border: { display: false },
                    ticks: {
                        stepSize: hourStep(max),
                        includeBounds: false, // no label at the very end, which isn't a whole hour
                        color: axis,
                        font: { size: 11, weight: "600" },
                        padding: 6,
                        callback: (value) => `${value}h`
                    }
                },
                y: {
                    grid: { display: false },
                    border: { display: false },
                    ticks: {
                        color: (context) => (rows[context.index]?.heading ? heading : axis),
                        font: (context) => ({ size: 12, weight: rows[context.index]?.heading ? "700" : "normal" }),
                        autoSkip: false,
                        crossAlign: "far",
                        callback(value) {
                            return rows[value] ? rowLabel(this.chart, rows[value]) : ""
                        }
                    }
                }
            },
            plugins: {
                legend: { display: false },
                budgetLine: { groups, color: line, overflow },
                groupHeadings: { headings, color: heading, over: line, hairline: grid },
                tooltip: {
                    displayColors: true,
                    callbacks: {
                        title: (items) => rows[items[0].dataIndex]?.title ?? "",
                        label: (item) => {
                            const r = rows[item.dataIndex]
                            if (!r) return ""
                            return r.over ? [r.range_label, r.meta, "Past the time set aside"] : [r.range_label, r.meta]
                        }
                    }
                }
            }
        }

        this.chart?.destroy()
        this.chart = new Chart(this.canvasTarget, {
            type: "bar",
            data,
            options,
            plugins: [budgetLine, groupHeadings]
        })
    }
}
