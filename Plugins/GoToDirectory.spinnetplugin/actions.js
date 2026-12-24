(() => {
  const t = spinnet.localized;
  const run = (handler, ...values) => spinnet.apps.runScript({script: "finder", handler, arguments: values});
  // Finder names an item by a file URL. A folder's ends in a slash, which
  // only the root keeps as a path.
  const pathOf = link => {
    if (typeof link !== "string" || !link.startsWith("file:///")) return null;
    const path = decodeURIComponent(link.slice("file://".length));
    return path.length > 1 ? path.replace(/\/$/, "") : path;
  };

  switch (commandID) {
    case "go-to-directory.go": {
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
      if (names.includes("..") || !run("showFolder", disk, names)) spinnet.open.path({path: full});
      return null;
    }
    case "go-to-directory.copy-path": {
      const selected = run("selectedLinks").map(pathOf).filter(Boolean);
      const paths = selected.length ? selected : [pathOf(run("currentFolderLink"))].filter(Boolean);
      if (!paths.length) return spinnet.ui.toast(t("This Finder window shows no folder."));
      spinnet.clipboard.write({text: paths.join("\n")});
      return spinnet.ui.toast(paths.length === 1 ? t("Path copied.") : t("{count} paths copied.", {count: paths.length}));
    }
    default:
      throw new Error("Unknown Go to Directory Command " + commandID);
  }
})()
