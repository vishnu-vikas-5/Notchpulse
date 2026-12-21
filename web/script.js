// Theme toggle: follows the system until the visitor picks one.
(function () {
  const root = document.documentElement;
  const button = document.querySelector(".theme-toggle");
  if (!button) return;
  button.addEventListener("click", () => {
    const systemDark = window.matchMedia("(prefers-color-scheme: dark)").matches;
    const current = root.dataset.theme || (systemDark ? "dark" : "light");
    const next = current === "dark" ? "light" : "dark";
    root.dataset.theme = next;
    localStorage.setItem("theme", next);
  });
})();

const reduced = window.matchMedia("(prefers-reduced-motion: reduce)").matches;

// Reveal on scroll.
(function () {
  const items = document.querySelectorAll(".reveal");
  if (reduced || !("IntersectionObserver" in window)) {
    items.forEach((el) => el.classList.add("in"));
    return;
  }
  const io = new IntersectionObserver((entries) => {
    entries.forEach((e) => {
      if (e.isIntersecting) { e.target.classList.add("in"); io.unobserve(e.target); }
    });
  }, { rootMargin: "0px 0px -8% 0px" });
  items.forEach((el) => io.observe(el));
})();

// Notch demo: hover in, show each module, collapse. Tabs below let visitors pick one.
(function () {
  const notch = document.getElementById("notch");
  if (!notch) return;
  const cursor = document.querySelector(".cursor");
  const tabs = document.querySelectorAll(".demo-tabs button");
  const titles = { health: "Health", music: "Music", alarm: "Alarm", calendar: "Calendar", shelf: "Shelf" };
  const order = ["health", "music", "calendar", "alarm", "shelf"];
  let timer = null;
  let step = 0;
  let pinned = false;

  function show(v) {
    notch.querySelectorAll(".pv").forEach((el) => el.classList.toggle("on", el.dataset.v === v));
    notch.querySelectorAll(".ptabs span").forEach((el) => el.classList.toggle("on", el.dataset.v === v));
    notch.querySelector(".ptitle").textContent = titles[v];
    tabs.forEach((b) => b.setAttribute("aria-selected", String(b.dataset.v === v)));
  }
  function open(v) { show(v); notch.classList.add("open"); }
  function close() { notch.classList.remove("open"); tabs.forEach((b) => b.setAttribute("aria-selected", "false")); }

  // Scripted loop.
  const script = [
    [1400, () => { close(); notch.classList.remove("wings"); cursor && cursor.classList.remove("show", "at-notch"); }],
    [1300, () => notch.classList.add("wings")],
    [900, () => cursor && cursor.classList.add("show")],
    [700, () => cursor && cursor.classList.add("at-notch")],
    ...order.map((v) => [v === "alarm" ? 3400 : 3000, () => open(v)]),
    [400, () => cursor && cursor.classList.remove("at-notch")],
    [900, () => { close(); cursor && cursor.classList.remove("show"); }],
  ];

  function tick() {
    const [wait, run] = script[step % script.length];
    run();
    step++;
    timer = setTimeout(tick, wait);
  }
  function stop() { clearTimeout(timer); timer = null; }

  tabs.forEach((b) => b.addEventListener("click", () => {
    pinned = true;
    stop();
    cursor && cursor.classList.remove("show");
    notch.classList.add("wings");
    open(b.dataset.v);
  }));

  if (reduced) { notch.classList.add("wings"); open("health"); return; }

  const io = new IntersectionObserver((entries) => {
    const visible = entries.some((e) => e.isIntersecting);
    if (visible && !timer && !pinned && !document.hidden) tick();
    if (!visible) stop();
  });
  io.observe(notch);
  document.addEventListener("visibilitychange", () => { if (document.hidden) stop(); });
})();

// Typing demo in the reminders tile.
(function () {
  const el = document.querySelector(".typed");
  if (!el) return;
  const phrases = (el.dataset.phrases || "").split("|");
  if (reduced) { el.textContent = phrases[0]; return; }
  let p = 0, i = 0, deleting = false;
  function step() {
    const text = phrases[p];
    if (!deleting) {
      i++;
      el.textContent = text.slice(0, i);
      if (i === text.length) { deleting = true; return setTimeout(step, 1600); }
      return setTimeout(step, 55);
    }
    i--;
    el.textContent = text.slice(0, i);
    if (i === 0) { deleting = false; p = (p + 1) % phrases.length; return setTimeout(step, 350); }
    setTimeout(step, 25);
  }
  step();
})();
