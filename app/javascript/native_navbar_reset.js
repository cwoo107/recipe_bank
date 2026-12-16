// In the iOS / Android app (Ruby Native), going back to a screen after saving
// something can't use Turbo's page cache (saving clears it), so the screen is
// fetched again. Until it arrives the web view still holds the page being
// left, and the app can read that page's bar — the calendar's Month / Week /
// Day, say — as the returning screen's, drawing it over the wordmark.
//
// So as a Back starts, the page being left gives up what it put in the bar,
// leaving the plain wordmark bar. It's kept out of Turbo's cache too, so a
// swipe back that's let go halfway loads it again with its bar intact.
// Does nothing on the website.
const PAGE_CHROME = "[data-native-navbar] > *, [data-native-fab]"

document.addEventListener("turbo:visit", ({ detail: { action } }) => {
    if (action !== "restore" || !document.querySelector("[data-native-app]")) return

    document.querySelectorAll(PAGE_CHROME).forEach((signal) => signal.remove())
    document.querySelector("[data-native-navbar]")?.removeAttribute("data-native-navbar-logo")

    const noCache = document.createElement("meta")
    noCache.name = "turbo-cache-control"
    noCache.content = "no-cache"
    document.head.append(noCache)
})
