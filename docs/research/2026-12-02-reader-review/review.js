function filterSections(selectId, marker, matches) {
  const select = document.getElementById(selectId);
  const sections = Array.from(document.querySelectorAll(marker));
  const apply = () => {
    for (const section of sections) section.hidden = !matches(section, select.value);
  };
  select.closest(".controls").hidden = false;
  select.addEventListener("change", apply);
  apply();
}
filterSections("workflow", "[data-workflow]", (section, value) => section.dataset.workflow === value);
filterSections(
  "market",
  "[data-group]",
  (section, value) => value === "all" || section.dataset.group === value,
);
window.addEventListener("beforeprint", () => {
  for (const detail of document.querySelectorAll("details:not([open])")) {
    detail.dataset.printOpened = "yes";
    detail.open = true;
  }
});
window.addEventListener("afterprint", () => {
  for (const detail of document.querySelectorAll("details[data-print-opened]")) {
    detail.open = false;
    delete detail.dataset.printOpened;
  }
});
