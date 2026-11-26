(function () {
  const slides = Array.from(document.querySelectorAll(".slide"));
  const curEl = document.getElementById("cur");
  const printMode = /(?:\?|&)print=1(?:&|$)/.test(location.search);
  let i = 0;

  function show(n) {
    i = Math.max(0, Math.min(n, slides.length - 1));
    slides.forEach((s, k) => s.classList.toggle("active", k === i));
    if (curEl) curEl.textContent = String(i + 1);
  }

  if (printMode) {
    document.body.classList.add("print-all");
    slides.forEach((s) => s.classList.add("active"));
    return;
  }

  show(0);
  document.addEventListener("keydown", (e) => {
    if (["ArrowRight", "PageDown", " ", "Enter"].includes(e.key)) {
      e.preventDefault();
      show(i + 1);
    } else if (["ArrowLeft", "PageUp", "Backspace"].includes(e.key)) {
      e.preventDefault();
      show(i - 1);
    } else if (e.key === "Home") show(0);
    else if (e.key === "End") show(slides.length - 1);
  });
  document.addEventListener("click", (e) => {
    if (e.target.closest("a, pre, code")) return;
    show(i + (e.clientX > window.innerWidth / 2 ? 1 : -1));
  });
})();
