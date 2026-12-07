// Thème, menu replié, sommaire et recherche. Sans ce script la page se lit
// entière : les boutons [data-js] sont masqués, le menu reste déplié.
const root = document.documentElement;

// Thème : celui du système, sauf choix gardé dans localStorage (lu dans <head>).
const modeButton = document.querySelector("[data-mode-toggle]");
const isDark = () => (root.dataset.mode ?? (matchMedia("(prefers-color-scheme: dark)").matches ? "dark" : "light")) === "dark";
const labelMode = () => (modeButton.textContent = isDark() ? "Thème clair" : "Thème sombre");
modeButton.addEventListener("click", () => {
  root.dataset.mode = isDark() ? "light" : "dark";
  try {
    localStorage.setItem("mode", root.dataset.mode);
  } catch {}
  // shortcut: un diagramme Mermaid déjà dessiné garde ses couleurs jusqu'au rechargement, à refaire si ça gêne.
  labelMode();
});
labelMode();

const menuButton = document.querySelector(".menu-toggle");
menuButton.addEventListener("click", () => menuButton.setAttribute("aria-expanded", root.classList.toggle("menu-open")));

// Le sommaire est déplié quand il a sa colonne (même seuil que style.css).
const toc = document.querySelector(".toc");
const wide = matchMedia("(min-width: 80.01rem)");
const syncToc = () => toc && (toc.open = wide.matches);
syncToc();
wide.addEventListener("change", syncToc);

// Recherche : Pagefind n'est chargé qu'à la première ouverture.
const dialog = document.querySelector("dialog.search");
let pagefind;
function openSearch() {
  if (dialog.open) return;
  dialog.showModal();
  pagefind ??= new Promise((resolve, reject) => {
    const css = Object.assign(document.createElement("link"), { rel: "stylesheet", href: "/pagefind/pagefind-ui.css" });
    const js = Object.assign(document.createElement("script"), { src: "/pagefind/pagefind-ui.js", onload: resolve, onerror: reject });
    document.head.append(css, js);
  }).then(
    () => new PagefindUI({ element: "#search", showImages: false, resetStyles: false }),
    () => {
      pagefind = undefined; // la prochaine ouverture réessaie
      document.querySelector("#search").textContent = "La recherche n'a pas pu se charger.";
    },
  );
  pagefind.then(() => dialog.querySelector("input")?.focus());
}
document.querySelector("[data-search]").addEventListener("click", openSearch);
dialog.addEventListener("click", (event) => event.target === dialog && dialog.close());
document.addEventListener("keydown", (event) => {
  const typing = event.target.closest?.("input, textarea, select, [contenteditable]");
  if ((event.key === "/" && !typing) || (event.key === "k" && (event.ctrlKey || event.metaKey))) {
    event.preventDefault();
    openSearch();
  }
});
