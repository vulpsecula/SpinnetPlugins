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
  const selectedPaths = () => run("selectedLinks").map(pathOf).filter(Boolean);
  const currentFolder = () => pathOf(run("currentFolderLink"));
  const nothingSelected = () => spinnet.ui.toast(t("Nothing is selected in Finder."));
  const noFolder = () => spinnet.ui.toast(t("This Finder window shows no folder."));
  // An App is a path from the App picker, or a bundle identifier.
  const chosenApp = typeof input === "string" ? input.trim() : "";

  switch (commandID) {
    case "finder.copy-path": {
      const selected = selectedPaths();
      const paths = selected.length ? selected : [currentFolder()].filter(Boolean);
      if (!paths.length) return noFolder();
      spinnet.clipboard.write({text: paths.join("\n")});
      return spinnet.ui.toast(paths.length === 1 ? t("Path copied.") : t("{count} paths copied.", {count: paths.length}));
    }
    case "finder.copy-name": {
      // Finder shows a slash where the file system stores a colon.
      const names = selectedPaths().map(path => path.split("/").pop().replace(/:/g, "/") || path);
      if (!names.length) return nothingSelected();
      spinnet.clipboard.write({text: names.join("\n")});
      return spinnet.ui.toast(names.length === 1 ? t("Name copied.") : t("{count} names copied.", {count: names.length}));
    }
    case "finder.open-in-terminal": {
      const folder = currentFolder();
      if (!folder) return noFolder();
      spinnet.open.path({path: folder, application: chosenApp || "com.apple.Terminal"});
      return null;
    }
    case "finder.open-with": {
      if (!chosenApp) return spinnet.ui.toast(t("Choose an App for Open With first."));
      const paths = selectedPaths();
      if (!paths.length) return nothingSelected();
      if (paths.length > 20) return spinnet.ui.toast(t("Select at most 20 items to open."));
      for (const path of paths) spinnet.open.path({path, application: chosenApp});
      return null;
    }
    default:
      throw new Error("Unknown Finder Command " + commandID);
  }
})()
