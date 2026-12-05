const calm = window.matchMedia("(prefers-reduced-motion: reduce)").matches;

/* The opening line, sung once word by word. */
const sung = document.querySelector(".sung");
const spoken = sung.dataset.sing.split(" ").map((text) => {
  const span = document.createElement("span");
  span.textContent = text + " ";
  sung.append(span);
  return span;
});
spoken.forEach((span, i) => (calm ? span.classList.add("on") : setTimeout(() => span.classList.add("on"), 500 + i * 330)));

/* The styles: the chosen one plays, and only while it can be seen. */
const videos = [...document.querySelectorAll(".screen video")];
const buttons = [...document.querySelectorAll(".choose button")];
let chosen = 0;
let inView = false;

// A clip is fetched only when it is first wanted.
function play() {
  videos.forEach((video, i) => {
    // With less motion each style stays a still picture.
    if (i !== chosen || !inView || calm) return video.pause();
    if (!video.src) video.src = video.dataset.src;
    video.play().catch(() => {});
  });
}

function choose(index) {
  chosen = index;
  videos.forEach((video, i) => video.classList.toggle("on", i === index));
  buttons.forEach((button, i) => button.setAttribute("aria-pressed", String(i === index)));
  document.documentElement.style.setProperty("--tint", buttons[index].dataset.tint);
  play();
}

buttons.forEach((button, i) => button.addEventListener("click", () => choose(i)));
new IntersectionObserver(([entry]) => { inView = entry.isIntersecting; play(); }, { threshold: 0.25 })
  .observe(document.querySelector(".screen"));

/* Terminal command. */
const copy = document.getElementById("copy");
copy.addEventListener("click", async () => {
  try {
    await navigator.clipboard.writeText(document.getElementById("command").textContent);
    copy.textContent = "Copied";
  } catch {
    getSelection().selectAllChildren(document.getElementById("command"));
    copy.textContent = "Press ⌘C";
  }
  setTimeout(() => { copy.textContent = "Copy"; }, 1800);
});

if (/Windows/.test(navigator.userAgent)) document.documentElement.classList.add("for-windows");

fetch("https://api.github.com/repos/amnotpopichu/kopi/releases?per_page=10")
  .then((response) => (response.ok ? response.json() : Promise.reject()))
  .then((releases) => {
    // Newest release that actually ships a disk image (skips Windows-only releases).
    let release, image;
    for (const candidate of releases) {
      if (candidate.draft || candidate.prerelease) continue;
      const dmg = candidate.assets.find((asset) => asset.name.endsWith(".dmg"));
      if (dmg) { release = candidate; image = dmg; break; }
    }
    if (!image) return;
    document.querySelectorAll(".download").forEach((link) => { link.href = image.browser_download_url; });
    document.querySelectorAll(".need").forEach((note) => {
      note.textContent = `Version ${release.tag_name.replace(/^v/, "")}, ${(image.size / 1048576).toFixed(1)} MB. Free. macOS 14.2 or later, Apple silicon.`;
    });
  })
  .catch(() => {});
