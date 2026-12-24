(() => {
  const t = spinnet.localized;
  const path = typeof input === "string" ? input.trim() : "";
  if (!path) return spinnet.ui.toast(t("Choose a directory for Go to Directory first."));
  if (!/^(\/|~\/|~$)/.test(path)) return spinnet.ui.toast(t("The directory must be a full path or start with ~/."));
  const full = path === "~" ? "~/" : path;
  if (spinnet.window.goToFolder({path: full}).shown) return null;
  // Finder shows a slash where the file system stores a colon.
  let names = path.split("/").filter(name => name && name !== ".").map(name => name.replace(/:/g, "/"));
  let disk = "";
  if (names[0] === "~") [disk, ...names] = names;
  else if (names[0] === "Volumes" && names.length > 1) [, disk, ...names] = names;
  // Finder does not find links, hidden folders or packages by name.
  // Spinnet then opens the path itself, or says that it does not exist.
  if (names.includes("..") || !spinnet.apps.runScript({script: "finder", handler: "showFolder", arguments: [disk, names]})) {
    spinnet.open.path({path: full});
  }
  return null;
})()
