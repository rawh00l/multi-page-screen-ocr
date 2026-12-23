(function () {
  try {
    var pref = localStorage.getItem("mlpocr_theme") || "auto";
    var actual =
      pref === "light" || pref === "dark"
        ? pref
        : window.matchMedia && window.matchMedia("(prefers-color-scheme: light)").matches
        ? "light"
        : "dark";
    document.documentElement.setAttribute("data-theme", actual);
    var meta = document.querySelector('meta[name="theme-color"]');
    if (meta) meta.setAttribute("content", actual === "light" ? "#f6f8fb" : "#020202");
  } catch (e) {}
})();
