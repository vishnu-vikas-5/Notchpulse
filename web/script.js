// Theme toggle: follows the system until the visitor picks one.
(function () {
  const root = document.documentElement;
  const button = document.querySelector(".theme-toggle");
  if (button) {
    button.addEventListener("click", () => {
      const systemDark = window.matchMedia("(prefers-color-scheme: dark)").matches;
      const current = root.dataset.theme || (systemDark ? "dark" : "light");
      const next = current === "dark" ? "light" : "dark";
      root.dataset.theme = next;
      localStorage.setItem("theme", next);
    });
  }
})();

// Animated notch mock: collapsed -> wings -> open on each module -> alarm.
(function () {
  const notch = document.querySelector(".notch");
  if (!notch) return;
  const reduced = window.matchMedia("(prefers-reduced-motion: reduce)").matches;
  const views = ["health", "music", "calendar", "alarm"];

  function show(view) {
    notch.querySelectorAll(".view").forEach((v) => v.classList.toggle("on", v.classList.contains(view)));
    notch.querySelectorAll(".tab").forEach((t) => t.classList.toggle("on", t.dataset.tab === view));
  }

  if (reduced) {
    notch.classList.add("open");
    show("health");
    return;
  }

  const steps = [
    { wait: 1200, run: () => { notch.classList.remove("open"); notch.classList.remove("with-wings"); } },
    { wait: 1400, run: () => notch.classList.add("with-wings") },
    ...views.map((v) => ({ wait: v === "alarm" ? 3200 : 2800, run: () => { show(v); notch.classList.add("open"); } })),
    { wait: 1600, run: () => notch.classList.remove("open") },
  ];

  let i = 0;
  let timer = null;
  function next() {
    const step = steps[i % steps.length];
    step.run();
    i += 1;
    timer = setTimeout(next, step.wait);
  }

  // Only animate while the mock is on screen and the tab is visible.
  const observer = new IntersectionObserver((entries) => {
    const visible = entries.some((e) => e.isIntersecting);
    if (visible && !timer && !document.hidden) next();
    if (!visible && timer) { clearTimeout(timer); timer = null; }
  });
  observer.observe(notch);
  document.addEventListener("visibilitychange", () => {
    if (document.hidden && timer) { clearTimeout(timer); timer = null; }
    else if (!document.hidden && !timer) next();
  });
})();
