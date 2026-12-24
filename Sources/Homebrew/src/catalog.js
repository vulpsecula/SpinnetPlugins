// SPDX-License-Identifier: MIT
// Presentation policy for Host-projected Homebrew objects. No process or I/O.
const t = spinnet.localized;
const brewCatalog = (() => {
  const sections = ["list","search","outdated","adopt","services","tap","cleanup","autoremove"];
  const titles = [t("List"),t("Search"),t("Outdated"),t("Adopt"),t("Services"),t("Tap"),t("Cleanup"),t("Autoremove")];
  // Group IDs in display order. Rows are grouped by ID; only the title is display text.
  const groupTitles = {running:t("Running"),stopped:t("Stopped"),ready:t("Ready to Adopt"),likely:t("Likely Adoptable"),unlikely:t("Probably Not Adoptable"),cannot:t("Cannot Adopt"),
    pinnedCasks:t("Pinned Casks"),pinnedFormulae:t("Pinned Formulae"),casks:t("Casks"),formulae:t("Formulae"),dependencies:t("Dependencies"),pinned:t("Pinned")};
  const key = item => item.kind + ":" + item.name;
  function id(value) {
    let a = 2166136261, b = 5381;
    for (let i = 0; i < value.length; i++) { a = Math.imul(a ^ value.charCodeAt(i),16777619); b = Math.imul(b,33) ^ value.charCodeAt(i); }
    return "row-" + (a >>> 0).toString(16) + "-" + (b >>> 0).toString(16);
  }
  const text = value => String(value == null ? "" : value).replace(/([\\`*_{}\[\]<>])/g,"\\$1");
  const queryValid = value => /^[a-z0-9+_.@][a-z0-9+_.@-]{1,63}$/.test(value);
  const tapValid = value => /^[a-z0-9][a-z0-9_.-]{0,63}\/[a-z0-9][a-z0-9_.-]{0,63}$/.test(value);
  function appIcon(bundleID, symbol) {
    if (typeof bundleID === "string" && bundleID.length <= 255 && /^[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)+$/.test(bundleID)) {
      return {app:bundleID,symbol};
    }
    return {symbol};
  }
  function packageIcon(item) {
    return item.kind === "cask" ? appIcon(item.bundle_id,"app") : {symbol:"terminal"};
  }
  function packages(result, inventory) {
    const installed = new Map((inventory && inventory.packages || []).map(item => [key(item),item]));
    const complete = !!inventory && !inventory.truncated;
    return (result && result.packages || []).map(item => {
      const previous = result.operation === "search" ? installed.get(key(item)) : null;
      const merged = Object.assign({},previous || {},item);
      merged.isInstalled = !!previous || !!item.installed_version || result.operation === "installed" || result.operation === "outdated";
      merged.installationKnown = merged.isInstalled || complete;
      if (result.operation === "outdated") merged.outdated = true;
      return merged;
    });
  }
  function primary(item) {
    if (!item.installationKnown || item.disabled || (item.isInstalled && item.pinned)) return "details";
    if (!item.isInstalled) return "install";
    return item.outdated ? "upgrade" : "details";
  }
  // What the item's menu offers: its page, then what can be done with it now.
  // A page declares at most six, so Search leaves pinning to the package's page.
  function actions(item, screen) {
    const result = ["details"], next = primary(item);
    if (next !== "details") result.push(next,"preview");
    if (["list","outdated"].includes(screen)) result.push(item.pinned ? "unpin" : "pin");
    if (screen === "outdated") return item.pinned ? result : result.concat("include");
    return item.isInstalled ? result.concat("uninstall") : result;
  }
  function group(item, screen) {
    if (screen === "outdated") return item.pinned ? "pinned" : item.kind === "cask" ? "casks" : "formulae";
    if (item.pinned) return item.kind === "cask" ? "pinnedCasks" : "pinnedFormulae";
    if (item.kind === "cask") return "casks";
    return item.installed_as_dependency && !item.installed_on_request ? "dependencies" : "formulae";
  }
  function grouped(items, groupOf) {
    const groups = new Map();
    for (const item of items) { const name = groupOf(item); if (!groups.has(name)) groups.set(name,[]); groups.get(name).push(item); }
    return Object.keys(groupTitles).filter(name => groups.has(name)).map(name => ({id:id(name),title:groupTitles[name],items:groups.get(name)}));
  }
  function byteLength(value) {
    const string = JSON.stringify(value);
    let size = 0;
    for (const character of string) { const point = character.codePointAt(0); size += point < 128 ? 1 : point < 2048 ? 2 : point < 65536 ? 3 : 4; }
    return size;
  }
  // A read result fits the wire budget, but the cache envelope also costs bytes.
  function bounded(result) {
    const copy = JSON.parse(JSON.stringify(result));
    if (byteLength(copy) <= 480 * 1024) return copy;
    for (const field of ["packages","applications","taps"]) if (Array.isArray(copy[field])) {
      while (copy[field].length && byteLength(copy) > 480 * 1024) copy[field].pop();
      copy.truncated = true;
    }
    return copy;
  }
  return {sections,titles,key,id,text,queryValid,tapValid,appIcon,packageIcon,packages,primary,actions,group,grouped,byteLength,bounded};
})();
