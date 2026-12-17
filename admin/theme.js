// Set the saved light/dark theme before the page draws (kept as a file so the security policy can block inline scripts).
var t = "light";
try { t = localStorage.getItem("abvp.admin.theme") || "light"; } catch (e) {}
document.documentElement.dataset.theme = t;
