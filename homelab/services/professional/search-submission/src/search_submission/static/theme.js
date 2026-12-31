// Runs before the first paint, so a chosen theme does not flash. Without a choice the page is
// dark or light like the system.
try {
  const theme = localStorage.getItem("theme");
  if (theme === "dark" || theme === "light")
    document.documentElement.dataset.theme = theme;
} catch {
  // storage is blocked: keep following the system
}
