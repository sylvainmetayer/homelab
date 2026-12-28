// Thème, sommaire et recherche. Sans ce script la page se lit entière : les
// boutons [data-js] sont masqués, la table des pages s'ouvre sans lui.
const root = document.documentElement;

// Thème : celui du système, sauf choix gardé dans localStorage (lu dans <head>).
const modeButtons = document.querySelectorAll("[data-mode-toggle]");
const isDark = () => (root.dataset.mode ?? (matchMedia("(prefers-color-scheme: dark)").matches ? "dark" : "light")) === "dark";
const labelMode = () => modeButtons.forEach((button) => (button.textContent = isDark() ? "Thème clair" : "Thème sombre"));
modeButtons.forEach((button) =>
  button.addEventListener("click", () => {
    root.dataset.mode = isDark() ? "light" : "dark";
    try {
      localStorage.setItem("mode", root.dataset.mode);
    } catch {}
    // shortcut: un diagramme Mermaid déjà dessiné garde ses couleurs jusqu'au rechargement, à refaire si ça gêne.
    labelMode();
  }),
);
labelMode();

// La table des pages se referme à Échap ou d'un clic en dehors.
const pages = document.querySelector(".pages");
document.addEventListener("keydown", (event) => event.key === "Escape" && pages.open && ((pages.open = false), pages.querySelector("summary").focus()));
document.addEventListener("click", (event) => pages.open && !pages.contains(event.target) && (pages.open = false));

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
// Un clic dans le remplissage du dialogue vise aussi `dialog` : on compare à son rectangle.
dialog.addEventListener("click", (event) => {
  const box = dialog.getBoundingClientRect();
  if (event.target === dialog && (event.clientX < box.left || event.clientX > box.right || event.clientY < box.top || event.clientY > box.bottom)) dialog.close();
});
document.addEventListener("keydown", (event) => {
  const typing = event.target.closest?.("input, textarea, select, [contenteditable]");
  if ((event.key === "/" && !typing && !event.ctrlKey && !event.metaKey && !event.altKey) || (event.key === "k" && (event.ctrlKey || event.metaKey))) {
    event.preventDefault();
    openSearch();
  }
});

// « Copier » au-dessus de chaque bloc de code : sur un téléphone, sélectionner une longue commande est pénible.
document.querySelectorAll('main pre[class^="language-"]').forEach((pre) => {
  const button = Object.assign(document.createElement("button"), { type: "button", className: "copy", textContent: "Copier" });
  button.setAttribute("aria-live", "polite");
  button.addEventListener("click", async () => {
    try {
      await navigator.clipboard.writeText(pre.textContent.trimEnd());
      button.textContent = "Copié";
    } catch {
      getSelection().selectAllChildren(pre); // presse-papiers refusé : le bloc est sélectionné, reste à copier
      button.textContent = "Sélectionné, à copier";
    }
    setTimeout(() => (button.textContent = "Copier"), 2000);
  });
  const box = Object.assign(document.createElement("div"), { className: "code" });
  pre.replaceWith(box);
  box.append(button, pre);
});

// Un bloc plus large que la page défile aussi au clavier (Safari ne le fait pas seul).
function scrollableByKeyboard() {
  document.querySelectorAll("main :is(pre, table)").forEach((block) => (block.scrollWidth > block.clientWidth ? (block.tabIndex = 0) : block.removeAttribute("tabindex")));
}
scrollableByKeyboard();
addEventListener("resize", scrollableByKeyboard);
document.fonts.ready.then(scrollableByKeyboard); // une police arrivée tard élargit un bloc
