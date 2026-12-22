const entryMode = "outdated";
// SPDX-License-Identifier: MIT
// Presentation policy for Host-projected Homebrew objects. No process or I/O.
const t = spinnet.localized;
const brewCatalog = (() => {
  const sections = ["list","search","outdated","update","adopt","services","tap","doctor","cleanup"];
  const titles = [t("List"),t("Search"),t("Outdated"),t("Update"),t("Adopt"),t("Services"),t("Tap"),t("Doctor"),t("Cleanup")];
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
  function actions(item) {
    const result = ["activate","details"];
    if (item.isInstalled) result.push("uninstall",item.pinned ? "unpin" : "pin");
    if (primary(item) === "install" || primary(item) === "upgrade") result.push("preview");
    return [...new Set(result)];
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

// SPDX-License-Identifier: MIT
(() => {
  const c = spinnet.ui.components, model = brewCatalog;
  const e = event || {}, upgradeLimit = 50;
  const mode = model.sections.includes(entryMode) ? entryMode : "list";
  const s = Object.assign({screen:mode,section:mode,query:"",kind:"both",serial:0,instance:Date.now().toString(36) + Math.random().toString(36).slice(2),
    caches:{},read:null,queue:[],error:"",notice:"",detail:null,preview:null,origin:null,
    taskID:null,waiting:false,admitted:false,running:false,stopping:false,pendingTask:null,seen:[],output:"",truncated:false,
    taskTitle:"",taskInput:null,taskResult:null,returnTo:null,catalogRefresh:false,report:"doctor",tap:"",adoptionFilter:"available",rawReturn:null},state || {});
  // Existing pinned views and task return routes use the surviving selection page.
  for (const field of ["screen","section"]) if (s[field] === "upgrade") s[field] = "outdated";
  if (s.returnTo && s.returnTo.section === "upgrade") s.returnTo = Object.assign({},s.returnTo,{section:"outdated"});
  const reset = [], cacheMemo = {};
  let operation, upgradeError;
  const busy = () => s.waiting || s.running;
  const pageID = () => "homebrew-" + s.screen;
  const collectionID = () => "objects-" + s.section;
  const prefix = "homebrew.browser.v3.";

  // Large inventories live in bounded Plugin Storage, never in the 64 KiB view state.
  // A generation mismatch cannot supply rows to an older view or its queued actions.
  function cached(slot) {
    if (!s.caches[slot]) return null;
    if (Object.prototype.hasOwnProperty.call(cacheMemo,slot)) return cacheMemo[slot];
    try {
      const saved = spinnet.storage.get(prefix + slot);
      return cacheMemo[slot] = saved && saved.generation === s.caches[slot] ? saved.data : null;
    } catch (error) { s.error = t(error.message || "Stored package data is unavailable. Refresh to retry."); return null; }
  }
  function save(slot,data) {
    const generation = s.instance + "-" + (++s.serial);
    try {
      const value = model.bounded(data);
      spinnet.storage.set({key:prefix + slot,value:{generation,data:value}});
      s.caches[slot] = generation; cacheMemo[slot] = value;
      return value;
    } catch (error) { s.error = t(error.message || "Package data could not be saved. Refresh to retry."); return null; }
  }
  function read(input,purpose,slot) { return {input:Object.assign({tool:"homebrew"},input),purpose,slot}; }
  function nextRead() {
    if (!s.read && s.queue.length) s.read = Object.assign({id:"read-" + (++s.serial)},s.queue.shift());
  }
  function request(requests) {
    s.read = null; s.queue = requests; s.error = "";
    for (const pending of requests) if (["details","preview","tap-details","report","raw","autoremove"].includes(pending.slot)) { s.caches[pending.slot] = null; delete cacheMemo[pending.slot]; }
    nextRead();
  }
  function refresh(section = s.section) {
    s.preview = null; s.error = "";
    if ((section === "outdated") && s.caches.selection && !cached("selection")) { s.caches.selection = null; delete cacheMemo.selection; s.error = ""; }
    if (["list","search"].includes(section)) {
      const requests = [read({operation:"installed"},"inventory","inventory")];
      if (section === "search" && model.queryValid(s.query.trim().toLowerCase())) requests.push(read({operation:"search",query:s.query.trim().toLowerCase()},"catalog","search"));
      request(requests);
    } else if ((section === "outdated")) request([read({operation:"outdated"},"upgrades","upgrades")]);
    else if (section === "services") request([read({operation:"services"},"catalog","services")]);
    else if (section === "tap") request([read({operation:"taps"},"catalog","taps")]);
    else if (section === "adopt") request([read({operation:"adoptionCandidates"},"catalog","adoption")]);
    else if (section === "cleanup") request([read({operation:"previewAutoremove"},"autoremove","autoremove")]);
    else if (section === "doctor") request([read({operation:"commandOutput",command:s.report},"report","report")]);
    else { s.read = null; s.queue = []; }
  }
  function navigate(section) {
    s.section = section; s.screen = section; s.origin = null; s.detail = null; s.preview = null;
    s.query = "";
    s.caches.search = null; delete cacheMemo.search;
    s.kind = "both"; s.notice = ""; s.output = ""; s.truncated = false; s.report = "doctor";
    reset.push("section","query-" + section,"kind","report");
    s.error = "";
    if (["outdated","adopt","tap"].includes(section)) startTask({operation:"refreshCatalog"},t("Update Homebrew"));
    else refresh();
  }
  function finishCatalogRefresh(useLocal) {
    const route = s.returnTo || {section:s.section,query:s.query,kind:s.kind};
    s.catalogRefresh = false; s.taskID = null; s.taskResult = null;
    reset.push("section","query-" + route.section,"kind","report");
    s.screen = route.section; s.section = route.section; s.query = route.query; s.kind = route.kind;
    s.caches = {}; Object.keys(cacheMemo).forEach(key => { delete cacheMemo[key]; });
    s.notice = useLocal ? t("Homebrew update did not complete. Showing local data.") : t("Homebrew updated.");
    refresh();
  }
  function showOutput(value,truncated) {
    const raw = typeof value === "string" ? value : "";
    s.output = raw.slice(-12000);
    if (s.output.charCodeAt(0) >= 0xdc00 && s.output.charCodeAt(0) <= 0xdfff) s.output = s.output.slice(1);
    s.truncated = !!truncated || raw.length > 12000;
  }
  function taskUnavailable() {
    s.waiting = false; s.running = false; s.stopping = false; s.pendingTask = null;
    s.taskInput = null;
    s.taskResult = {outcome:"unknown",reason:t("Result unavailable. The Task is no longer listed.")};
  }
  function removeCachedPackages(slot,keys) {
    const data = cached(slot);
    if (!data || !data.packages) return;
    const packages = data.packages.filter(item => !keys.has(model.key(item)));
    if (packages.length !== data.packages.length) save(slot,Object.assign({},data,{packages}));
  }
  function applyCompletedPackageTask(task) {
    if (!task || !["upgrade","upgradeSelected","uninstall"].includes(task.operation)) return;
    const names = task.operation === "upgradeSelected" ? task.names : [task.name];
    const keys = new Set(names.map(name => model.key({kind:task.kind,name})));
    if (task.operation === "uninstall") removeCachedPackages("inventory",keys);
    else {
      removeCachedPackages("upgrades",keys);
      const selection = cached("selection");
      if (selection && selection.included) {
        const included = selection.included.filter(key => !keys.has(key));
        if (included.length !== selection.included.length) save("selection",{included});
      }
    }
  }
  function applyTask(task,withOutput = true) {
    const endedNow = busy() && task.status === "ended";
    s.pendingTask = null; s.taskID = task.id; s.waiting = false; s.running = task.status !== "ended";
    s.stopping = s.running && (s.stopping || task.status === "stopping");
    if (withOutput) showOutput(typeof task.output === "string" ? task.output : (task.log || []).join("\n"),task.output_truncated);
    if (!s.running) {
      s.taskResult = task.result || {outcome:"unknown"};
      if (endedNow) {
        if (s.taskResult.outcome === "completed") applyCompletedPackageTask(s.taskInput);
        s.taskInput = null;
        if (s.catalogRefresh && s.taskResult.outcome === "completed") finishCatalogRefresh(false);
        else if (!s.catalogRefresh) refresh(s.returnTo && s.returnTo.section || s.section);
      }
    }
  }
  function selectedTask(activities) {
    const id = s.taskID || s.pendingTask && s.pendingTask.id;
    return id ? activities.find(item => item.id === id) : s.waiting ?
      activities.find(item => item.kind === "task" && item.tool === "homebrew" && !s.seen.includes(item.id)) : null;
  }
  function currentPackages() {
    const slot = s.section === "list" ? "inventory" : s.section === "search" ? "search" : "upgrades";
    const data = cached(slot), inventory = cached("inventory");
    return {data,items:model.packages(data,inventory)};
  }
  function selected(item) {
    const selection = cached("selection");
    if (s.caches.selection && !selection) { s.error = t("Upgrade selection is unavailable. Refresh and review the selection before retrying."); return false; }
    return !item.pinned && (selection && selection.included || []).includes(model.key(item));
  }
  function details(item) {
    s.origin = {section:s.section,query:s.query,kind:s.kind,screen:s.screen === "tap-details" ? "tap-details" : s.section,tap:s.screen === "tap-details" && s.detail ? s.detail.tap : null};
    s.detail = {kind:item.kind,name:item.name,isInstalled:item.isInstalled,installationKnown:item.installationKnown};
    s.screen = "details"; s.preview = null;
    request([read({operation:"info",kind:item.kind,names:[item.name]},"details","details")]);
  }
  function autoremoveReady(result) {
    return result && result.available === true && result.succeeded === true && result.complete === true &&
      result.no_op === false && Array.isArray(result.packages) && result.packages.length > 0;
  }
  function startTask(task,title) {
    if (busy() || s.error) return;
    // Entry may request only the separately scoped fixed catalog refresh.
    // No read/Task completion queues a mutation, and a refusal never replays one.
    s.catalogRefresh = task.operation === "refreshCatalog";
    s.returnTo = s.origin || {section:s.section,query:s.query,kind:s.kind};
    s.read = null; s.queue = []; s.screen = "task";
    s.taskTitle = title; s.taskInput = task; s.taskResult = null; s.taskID = null; s.waiting = true; s.admitted = false; s.running = false; s.stopping = false; s.pendingTask = null;
    s.seen = (spinnet.activities.list() || []).map(item => item.id);
    showOutput("",false);
    operation = spinnet.tools.startTask.operation(Object.assign({tool:"homebrew"},task),{id:"brew-task",notify:true});
  }
  // Whole sentences, so each reads naturally in every language.
  function taskTitle(action,name) {
    return {install:t("Install {name}",{name}),upgrade:t("Upgrade {name}",{name}),uninstall:t("Uninstall {name}",{name}),pin:t("Pin {name}",{name}),unpin:t("Unpin {name}",{name}),
      serviceStart:t("Start {name}",{name}),serviceStop:t("Stop {name}",{name}),serviceRestart:t("Restart {name}",{name}),
      tap:t("Add Tap {name}",{name}),untap:t("Remove Tap {name}",{name}),trust:t("Trust Tap {name}",{name}),untrust:t("Untrust Tap {name}",{name})}[action];
  }
  function packageTask(action,item) {
    if (!["install","upgrade","uninstall","pin","unpin"].includes(action)) return;
    if (["install","upgrade"].includes(action) && item.disabled) return;
    if (action === "upgrade" && (item.pinned || !item.outdated)) return;
    startTask({operation:action,kind:item.kind,name:item.name},taskTitle(action,item.name));
  }
  function actOnPackage(action,item) {
    if (action === "details") details(item);
    else if (action === "activate") {
      if ((s.section === "outdated") && item.pinned) packageTask("unpin",item);
      else if ((s.section === "outdated") && !selected(item)) {
        const selection = cached("selection");
        save("selection",{included:[...(selection && selection.included || []),model.key(item)]});
      }
      else { const primary = model.primary(item); if (primary === "details") details(item); else packageTask(primary,item); }
    } else if (action === "preview") previewPackage(item);
    else if (["uninstall","pin","unpin"].includes(action) && item.isInstalled) packageTask(action,item);
  }
  function previewPackage(item) {
    const action = model.primary(item);
    if (!["install","upgrade"].includes(action)) return;
    s.origin = {section:s.section,query:s.query,kind:s.kind,screen:s.screen === "tap-details" ? "tap-details" : s.section,tap:s.screen === "tap-details" && s.detail ? s.detail.tap : null};
    s.screen = "preview"; s.preview = {task:{operation:action,kind:item.kind,name:item.name},title:action === "install" ? t("Preview Installing {name}",{name:item.name}) : t("Preview Upgrading {name}",{name:item.name}),taskTitle:taskTitle(action,item.name)};
    request([read({operation:action === "install" ? "previewInstall" : "previewUpgrade",kind:item.kind,names:[item.name]},"preview","preview")]);
  }
  function allTitle(kind) { return kind === "cask" ? t("Upgrade All Casks") : t("Upgrade All Formulae"); }
  function selectedTitle(kind,count) {
    return kind === "cask" ? t("Upgrade {count} Selected Casks",{count}) : t("Upgrade {count} Selected Formulae",{count});
  }
  function previewSelection(kind) {
    const names = currentPackages().items.filter(item => item.kind === kind && selected(item)).map(item => item.name);
    if (!names.length || names.length > upgradeLimit) return;
    s.origin = {section:s.section,query:s.query,kind:s.kind}; s.screen = "preview";
    s.preview = {task:{operation:"upgradeSelected",kind,names},title:kind === "cask" ? t("Preview Selected Casks") : t("Preview Selected Formulae"),
      taskTitle:selectedTitle(kind,names.length)};
    request([read({operation:"previewUpgrade",kind,names},"preview","preview")]);
  }
  function ignoredApps() {
    if (!cacheMemo.ignored) {
      try {
        const saved = spinnet.storage.get(prefix + "ignored-apps");
        if (saved != null && (!Array.isArray(saved) || saved.some(item => typeof item !== "string"))) throw new Error(t("Ignored Apps data is invalid. Open Library, select Homebrew and choose \"Clear Plugin Data…\" to reset it."));
        cacheMemo.ignored = saved || [];
      } catch (error) { s.error = t(error.message || "Ignored Apps could not be loaded. Open Library, select Homebrew and choose \"Clear Plugin Data…\", then try again."); return null; }
    }
    return new Set(cacheMemo.ignored);
  }
  function ignoreApp(identity,ignored) {
    const values = ignoredApps();
    if (!values) return;
    if (ignored) values.add(identity); else values.delete(identity);
    const next = [...values].slice(-256);
    try { spinnet.storage.set({key:prefix + "ignored-apps",value:next}); cacheMemo.ignored = next; }
    catch (error) { s.error = t(error.message || "Ignored Apps could not be saved. Open Library, select Homebrew and choose \"Clear Plugin Data…\", then try again."); }
  }
  function returnToList() {
    const route = s.origin || s.returnTo || {section:s.section,query:"",kind:"both"};
    s.section = route.section; s.screen = route.screen || route.section; s.query = route.query; s.kind = route.kind;
    s.origin = null; s.detail = route.tap ? {tap:route.tap} : null; s.preview = null;
    s.read = null; s.queue = [];
    // Returning after a Task always reads reality, including partial failure/Stop.
    if (s.screen === "tap-details") {
      if (s.taskResult || !cached("tap-details")) request([read({operation:"taps",tap:s.detail.tap},"catalog","tap-details")]);
    } else if (s.taskResult || !cached(s.section === "list" ? "inventory" : s.section === "search" ? "search" : s.section === "outdated" ? "upgrades" : s.section === "tap" ? "taps" : s.section === "adopt" ? "adoption" : s.section)) refresh();
    s.taskResult = null;
  }
  function showRaw() {
    let input;
    if (s.screen === "details" && s.detail) input = {operation:"commandOutput",command:"info",kind:s.detail.kind,package:s.detail.name};
    else if (["list","search","outdated","services","tap"].includes(s.screen)) {
      if (s.section === "search" && !model.queryValid(s.query.trim().toLowerCase())) return;
      input = {operation:"commandOutput",command:s.section};
      if (["list","search","outdated"].includes(s.section) && s.kind !== "both") input.kind = s.kind;
      if (s.section === "search") input.package = s.query.trim().toLowerCase();
      if (s.section === "services") input.action = "list";
    }
    if (!input) return;
    s.rawReturn = {screen:s.screen,section:s.section,query:s.query,kind:s.kind,error:s.error}; s.screen = "raw";
    request([read(input,"raw","raw")]);
  }

  const starting = !state || !Object.keys(state).length;
  if (starting || (e.type === "called" && !busy())) navigate(mode);
  if (!busy() && e.type === "field_changed" && e.values) {
    if (e.field === "section" && model.sections.includes(e.values.section) && e.values.section !== s.section) navigate(e.values.section);
    else if (e.field === "query-" + s.section && typeof e.values[e.field] === "string") {
      s.query = e.values[e.field].slice(0,256); reset.push(collectionID());
      if (s.section === "search") {
        s.caches.search = null;
        const query = s.query.trim().toLowerCase();
        if (model.queryValid(query)) request([...(cached("inventory") ? [] : [read({operation:"installed"},"inventory","inventory")]),read({operation:"search",query},"catalog","search")]);
        else { s.read = null; s.queue = []; s.error = query && query.length >= 2 ? t("Enter 2–64 characters: letters, numbers, +, _, ., @ or -.") : ""; }
      }
    } else if (e.field === "kind" && ["both","formula","cask"].includes(e.values.kind)) { s.kind = e.values.kind; reset.push(collectionID()); }
    else if (e.field === "report" && ["doctor","config","version"].includes(e.values.report)) { s.report = e.values.report; refresh("doctor"); }
    else if (e.field === "tap-name" && typeof e.values["tap-name"] === "string") s.tap = e.values["tap-name"].trim().slice(0,129);
    else if (e.field === "adoption-filter" && ["available","ignored"].includes(e.values["adoption-filter"])) { s.adoptionFilter = e.values["adoption-filter"]; reset.push(collectionID()); }
  }
  if (e.type === "source_delivered" && s.read && e.source === s.read.id) {
    const pending = s.read; s.read = null;
    if (e.failure) { s.error = t(e.failure.message || "Homebrew data could not be loaded. Refresh or update Homebrew."); s.queue = []; }
    else {
      const result = e.result || {};
      if (save(pending.slot,result)) {
        if (pending.purpose === "details") {
          const item = (result.packages || []).find(item => item.kind === s.detail.kind && item.name === s.detail.name);
          if (!item) s.error = t("Package details are unavailable. Refresh to retry.");
        }
        if (pending.purpose === "preview" && (!result.succeeded || result.available === false)) s.notice = t(result.summary || result.reason || "Homebrew could not complete this preview.");
      }
    }
    nextRead();
  }
  if (e.type === "operation_finished" && e.operation === "brew-task" && s.waiting) {
    s.admitted = e.outcome === "succeeded"; s.waiting = s.admitted;
    if (!s.admitted) { s.pendingTask = null; s.taskInput = null; s.taskResult = {outcome:e.outcome,reason:e.reason || "not_started"}; }
    else if (s.pendingTask) applyTask(s.pendingTask,false);
  }
  if (e.type === "operation_finished" && e.operation === "stop" && e.outcome !== "succeeded") {
    if (["task_not_found","task_finished"].includes(e.reason)) taskUnavailable();
    else { s.stopping = false; s.error = t("The Task could not be stopped. {reason}",{reason:reasonText(e.reason) || outcomeText({outcome:e.outcome})}); }
  }
  if (e.type === "source_delivered" && e.source === "brew-activities" && (busy() || s.taskID)) {
    if (e.failure) s.error = t(e.failure.message || "Task status is temporarily unavailable.");
    else {
      const activities = Array.isArray(e.result) ? e.result : [];
      let task = selectedTask(activities);
      if (!task && (s.running || s.waiting && s.admitted)) {
        // Recheck an empty sampled snapshot before declaring the tracked task
        // unavailable; the sample may predate admission or a newer update.
        try {
          task = selectedTask(spinnet.activities.list() || []);
          if (!task) taskUnavailable();
        } catch (error) { s.error = t(error.message || "Task status is temporarily unavailable."); }
      }
      if (task) {
        if (s.waiting && !s.admitted) {
          // Preserve an early activity until the start outcome establishes
          // admission, without duplicating its bounded output in view state.
          showOutput(typeof task.output === "string" ? task.output : (task.log || []).join("\n"),task.output_truncated);
          s.pendingTask = {id:task.id,status:task.status,result:task.result || null};
        } else applyTask(task);
      }
    }
  }

  if (!busy() && e.type === "item_action" && e.collection === collectionID()) {
    if (["list","search","outdated"].includes(s.screen)) {
      const item = currentPackages().items.find(item => e.item && model.id(model.key(item)) === e.item.id);
      if (item) {
        if (e.action === "include" && (s.section === "outdated") && !item.pinned) {
          const selection = cached("selection"), included = new Set(selection && selection.included || []), key = model.key(item);
          if (included.has(key)) included.delete(key); else included.add(key);
          save("selection",{included:[...included]});
        } else actOnPackage(e.action,item);
      }
    } else if (s.screen === "services") {
      const service = (cached("services") && cached("services").services || []).find(item => e.item && model.id(item.name) === e.item.id);
      if (service && service.user_owned === true) {
        const action = e.action === "activate" ? (["started","scheduled"].includes(service.status) ? "serviceStop" : "serviceStart") : e.action === "restart" ? "serviceRestart" : null;
        if (action) startTask({operation:action,name:service.name},taskTitle(action,service.name));
      }
    } else if (s.screen === "tap") {
      const tap = (cached("taps") && cached("taps").taps || []).find(item => e.item && model.id(item.name) === e.item.id);
      if (tap && ["activate","remove","trust","untrust"].includes(e.action)) {
        if (e.action === "activate") {
          s.origin = {section:s.section,query:s.query,kind:s.kind}; s.detail = {tap:tap.name}; s.screen = "tap-details";
          request([read({operation:"taps",tap:tap.name},"catalog","tap-details"),read({operation:"installed"},"inventory","inventory")]);
        } else if (!tap.official) { const action = e.action === "remove" ? "untap" : e.action; startTask({operation:action,tap:tap.name},taskTitle(action,tap.name)); };
      }
    } else if (s.screen === "tap-details") {
      const data = cached("tap-details"), tap = data && (data.taps || []).find(item => item.name === s.detail.tap);
      const items = model.packages({operation:"search",packages:tap && tap.packages || []},cached("inventory"));
      const item = items.find(item => e.item && model.id(model.key(item)) === e.item.id);
      if (item) { s.origin = {section:"tap",screen:"tap-details",tap:s.detail.tap,query:s.query,kind:s.kind}; actOnPackage(e.action,item); }
    } else if (s.screen === "adopt") {
      const match = adoptionRows().find(item => e.item && item.id === e.item.id);
      if (match && (e.action === "ignore" || e.action === "restore" || e.action === "activate" && match.ignored)) ignoreApp(match.identity,e.action === "ignore");
      else if (match && e.action === "activate" && match.confidence !== "cannot") {
        s.origin = {section:s.section,query:s.query,kind:s.kind}; s.screen = "preview";
        s.preview = {title:t("Preview Adopting {name}",{name:match.name}),adoption:match.name};
        request([read({operation:"adoptionPreview",target:match.target,name:match.cask},"preview","preview")]);
      }
    }
  }
  if (e.type === "action_chosen") {
    const upgradeAction = /^upgrade-(all-)?(formula|cask)$/.exec(e.action);
    if (e.action === "stop" && s.running && !s.stopping && s.taskID) {
      s.stopping = true;
      operation = spinnet.activities.stop.operation({id:s.taskID},{id:"stop",notify:true});
    }
    if (!busy()) {
      if (e.action === "back" && s.screen === "raw" && s.rawReturn) {
        const route = s.rawReturn; s.screen = route.screen; s.section = route.section; s.query = route.query; s.kind = route.kind; s.error = route.error;
        s.read = null; s.queue = []; s.rawReturn = null;
      } else if (e.action === "back") returnToList();
      else if (e.action === "raw-output") showRaw();
      else if (e.action === "retry-catalog" && s.screen === "task" && s.catalogRefresh) {
        s.error = ""; startTask({operation:"refreshCatalog"},t("Update Homebrew"));
      } else if (e.action === "local-catalog" && s.screen === "task" && s.catalogRefresh) finishCatalogRefresh(true);
      else if (e.action === "refresh") refresh();
      else if (e.action === "cancel-read") { s.read = null; s.queue = []; s.notice = t("Cancelled. Refresh to retry."); }
      else if (e.action === "update-catalog" && s.screen === "update") startTask({operation:"update"},t("Update Homebrew"));
      else if (e.action === "cleanup" && s.screen === "cleanup") startTask({operation:"cleanup",days:120},t("Clean Old Downloads"));
      else if (e.action === "autoremove" && s.screen === "cleanup" && !s.read && autoremoveReady(cached("autoremove"))) startTask({operation:"autoremove"},t("Remove Unused Dependencies"));
      else if (upgradeAction && s.screen === "outdated") {
        const [,all,kind] = upgradeAction;
        const names = currentPackages().items.filter(item => item.kind === kind && (all ? !item.pinned : selected(item))).map(item => item.name);
        if (names.length && names.length <= upgradeLimit) startTask({operation:"upgradeSelected",kind,names},all ? allTitle(kind) : selectedTitle(kind,names.length));
        else if (names.length > upgradeLimit) upgradeError = t("Select up to {count} unpinned packages of one kind for this upgrade.",{count:upgradeLimit});
      } else if (["select-all","select-none"].includes(e.action) && (s.screen === "outdated")) save("selection",{included:e.action === "select-all" ? currentPackages().items.filter(item => !item.pinned).map(model.key) : []});
      else if (["preview-formula","preview-cask"].includes(e.action) && (s.screen === "outdated")) previewSelection(e.action === "preview-cask" ? "cask" : "formula");
      else if (e.action === "add-tap" && s.screen === "tap" && model.tapValid(s.tap)) startTask({operation:"tap",tap:s.tap},taskTitle("tap",s.tap));
      else if (s.screen === "details" && ["install","upgrade","uninstall","pin","unpin"].includes(e.action)) {
        const item = detailItem(); if (item && model.actions(item).includes(e.action) || item && model.primary(item) === e.action) packageTask(e.action,item);
      } else if (s.screen === "details" && e.action === "preview") { const item = detailItem(); if (item) previewPackage(item); }
      else if (e.action === "confirm-preview" && s.screen === "preview") {
        const result = cached("preview");
        if (!s.read && result && result.succeeded && result.available !== false) {
          if (s.preview.adoption && result.target) startTask({operation:"adopt",target:result.target},t("Adopt {name}",{name:s.preview.adoption}));
          else if (s.preview.task) startTask(s.preview.task,s.preview.taskTitle);
        }
      }
    }
  }
  nextRead();

  function detailItem() {
    if (!s.detail || !s.detail.name) return null;
    const result = cached("details"), record = result && (result.packages || []).find(item => item.kind === s.detail.kind && item.name === s.detail.name);
    if (!record) return null;
    return Object.assign({},record,{isInstalled:!!record.installed_version,installationKnown:true});
  }
  function adoptionRows() {
    const result = cached("adoption");
    const ignored = ignoredApps();
    if (!ignored) return [];
    return (result && result.applications || []).flatMap(app => (app.candidates && app.candidates.length ? app.candidates : [{name:"",confidence:"cannot"}]).map(candidate => ({id:model.id((app.identity || app.target) + ":" + candidate.name),identity:app.identity || app.target,ignored:ignored.has(app.identity || app.target),name:app.name,cask:candidate.name,target:app.target,version:app.version,bundle_id:app.bundle_id,confidence:candidate.confidence,reason:candidate.name ? t(candidate.reason || "") : t("No matching cask")})));
  }
  // Homebrew's own words for a service's state and a Task's result, and the
  // Host's reasons, as sentences. An unknown one is shown as it came.
  function serviceStatus(status) {
    return {started:t("Started"),scheduled:t("Scheduled"),stopped:t("Stopped"),none:t("Not started"),error:t("Error"),unknown:t("Unknown"),other:t("Other")}[status] || String(status || "");
  }
  function outcomeText(result) {
    const status = result.exit_status;
    if (result.outcome === "failed" && typeof status === "number") return t("Failed with exit status {status}.",{status});
    return {completed:t("Completed."),succeeded:t("Completed."),failed:t("Failed."),stopped:t("Stopped."),interrupted:t("Interrupted."),unknown:t("Result unknown."),
      refused:t("Not started."),declined:t("Declined."),expired:t("The confirmation expired."),cancelled:t("Cancelled.")}[result.outcome] || String(result.outcome || "");
  }
  function reasonText(reason) {
    return {not_started:t("The Task did not start."),
      tool_missing:t("Homebrew is not installed or could not be found."),tool_failed:t("Homebrew reported an error. Check the output."),tool_timed_out:t("Homebrew took too long to respond."),tool_busy:t("Homebrew is busy with another Task. Try again when it ends."),
      runner_refused:t("Spinnet could not run this Task."),system_authorization_unavailable:t("The administrator password prompt was unavailable."),privileged_result_lost:t("The result of a step that ran as administrator was lost. Check Homebrew before retrying."),
      manual_installation_required:t("Finish the installation by hand."),restart_required:t("Restart the Mac to finish."),logout_required:t("Log out to finish."),shutdown_required:t("Shut down the Mac to finish."),
      package_not_found:t("The package is no longer available."),source_not_allowed:t("Homebrew does not trust this package's tap."),already_installed:t("The package is already installed."),not_outdated:t("The package is up to date or pinned."),
      task_not_found:t("The Task is no longer listed."),task_finished:t("The Task has already ended."),plan_changed:t("The planned changes are different now. Review and confirm them again."),
      capability_denied:t("Access was not granted. Review it in Privacy & Permissions."),command_unavailable:t("The Homebrew Plugin changed or is unavailable. Open it again."),host_service_failed:t("Spinnet could not run this Task.")}[reason] || String(reason || "");
  }
  // Short facts, then a sentence about the row.
  function subtitle(facts,sentence) {
    const list = facts.filter(Boolean).join(t(", "));
    return (list && sentence ? t("{facts}: {description}",{facts:list,description:sentence}) : list || sentence || "").slice(0,256);
  }
  function buttons(id,values) { return c.actions({id,actions:values.map(([id,title]) => c.button({id,title}))}); }
  function windowItems(rows, start, count) {
    let window = rows.slice(start,start + count);
    if (count > 200) {
      window = window.map(({id,title,actions,marks,icon}) => ({id,title:title.slice(0,160),actions,marks,icon}));
      // Leave room for the rest of the page within the 256 KiB budget.
      if (model.byteLength(window) > 224 * 1024) window = window.map(({icon,...row}) => row);
    }
    return window.map(c.item);
  }
  let clipped = false;
  function literal(id,text,title) {
    const raw = String(text || "");
    clipped = clipped || raw.length > 16000;
    return c.text({id,text:raw.slice(-16000),title,format:"output"});
  }
  const content = [], sources = [];
  if (!busy() && !["task","details","preview","tap-details","raw"].includes(s.screen)) content.push(c.row({id:"navigation",content:[c.choiceField({id:"section",title:"Homebrew",choices:model.sections,choiceTitles:model.titles,value:s.section}),buttons("refresh-controls",[["refresh",t("Refresh")]].concat(["list","outdated","services","tap"].includes(s.screen) || s.screen === "search" && model.queryValid(s.query.trim().toLowerCase()) ? [["raw-output",t("Raw Output")]] : []))]}));
  if (["details","preview","tap-details","raw"].includes(s.screen)) content.push(buttons("back-controls",[["back",t("Back")]]));
  if (s.notice) content.push(c.text({id:"notice",text:model.text(s.notice),style:{color:"secondary"}}));
  if (s.read) content.push(c.text({id:"loading",text:s.read.purpose === "autoremove" ? t("Checking unused dependencies…") : t("Loading…"),style:{color:"secondary"}}));
  const browser = ["list","search","outdated","services","tap","adopt"].includes(s.screen);
  if (browser) {
    const bar = [c.textField({id:"query-" + s.section,title:s.screen === "search" ? t("Search") : t("Filter"),value:s.query,placeholder:s.screen === "search" ? t("Search packages…") : t("Filter this list…"),collection:collectionID()})];
    if (["list","search","outdated"].includes(s.screen)) bar.push(c.choiceField({id:"kind",title:t("Packages"),choices:["both","formula","cask"],choiceTitles:[t("All"),t("Formulae"),t("Casks")],value:s.kind}));
    content.push(c.row({id:"search-bar",content:bar}));
    let groups = [], actions = [], empty = s.read ? t("Loading…") : t("No results."), limited = false;
    const query = s.query.trim().toLowerCase();
    if (["list","search","outdated"].includes(s.screen)) {
      const catalog = currentPackages();
      const items = catalog.items.filter(item => (s.kind === "both" || s.kind === item.kind) && (s.screen === "search" || [item.name,item.title,item.description].filter(Boolean).join(" ").toLowerCase().includes(query)));
      limited = !!(catalog.data && catalog.data.truncated);
      groups = model.grouped(items,item => model.group(item,s.screen)).map(group => Object.assign(group,{items:group.items.map(item => {
        const versions = item.installed_version && item.version && item.outdated ? item.installed_version + " → " + item.version : item.installed_version || item.version || "";
        const primary = model.primary(item);
        return {id:model.id(model.key(item)),title:item.title || item.name,subtitle:subtitle([item.title && item.title !== item.name ? item.name : "",versions,item.pinned ? t("Pinned") : s.screen === "search" && item.isInstalled ? t("Installed") : ""],item.description),icon:model.packageIcon(item),actions:(s.screen === "outdated") ? ["activate","details",item.pinned ? "unpin" : "pin"].concat(item.pinned ? [] : ["include"]).concat(primary === "upgrade" ? ["preview"] : []) : model.actions(item),marks:(s.screen === "outdated") && selected(item) ? ["included"] : []};
      })}));
      actions = [c.itemAction({id:"activate",title:t("Open"),default:true}),c.itemAction({id:"details",title:t("Show Details")})];
      if ((s.screen === "outdated")) {
        actions.push(c.itemAction({id:"include",title:t("Include in Upgrade"),toggle:"included"}));
        const allButtons = [], selectedButtons = [];
        for (const kind of ["formula","cask"]) {
          const eligible = catalog.items.filter(item => item.kind === kind && !item.pinned);
          if (eligible.length) allButtons.push(["upgrade-all-" + kind,allTitle(kind)]);
          const count = eligible.filter(selected).length;
          if (count && count <= upgradeLimit) selectedButtons.push(["upgrade-" + kind,selectedTitle(kind,count)],["preview-" + kind,kind === "cask" ? t("Preview Selected Casks") : t("Preview Selected Formulae")]);
        }
        content.push(buttons("selection-controls",[...allButtons,...selectedButtons,["select-all",t("Select All")],["select-none",t("Deselect All")]]));
        content.push(c.text({id:"selection-help",text:t("Upgrade All includes all loaded unpinned packages, even when filtered. Each Task upgrades up to {count} packages.",{count:upgradeLimit}),style:{color:"secondary",fontSize:11}}));
      } else actions.push(c.itemAction({id:"uninstall",title:t("Uninstall")}));
      actions.push(c.itemAction({id:"pin",title:t("Pin")}),c.itemAction({id:"unpin",title:t("Unpin")}),c.itemAction({id:"preview",title:t("Preview Changes")}));
      empty = s.read ? t("Loading packages…") : s.screen === "search" && query.length < 2 ? t("Type at least two characters to search.") : !catalog.data ? t("Package data is unavailable. Refresh to retry.") : (s.screen === "outdated") ? t("No outdated packages.") : t("No matching packages.");
    } else if (s.screen === "services") {
      const data = cached("services"); limited = !!(data && data.truncated);
      const services = (data && data.services || []).filter(item => item.name.toLowerCase().includes(query));
      groups = model.grouped(services,item => ["started","scheduled"].includes(item.status) ? "running" : "stopped").map(group => Object.assign(group,{items:group.items.map(item => ({id:model.id(item.name),title:item.name,subtitle:item.user_owned === true ? serviceStatus(item.status) : t("{status}, managed outside your user account",{status:serviceStatus(item.status)}),actions:item.user_owned === true ? ["activate","restart"] : [],icon:{symbol:"server.rack"}}))}));
      actions = [c.itemAction({id:"activate",title:t("Start / Stop Service"),default:true}),c.itemAction({id:"restart",title:t("Restart Service")})];
      empty = s.read ? t("Loading services…") : data ? t("No Homebrew services found.") : t("Services are unavailable. Refresh to retry.");
    } else if (s.screen === "tap") {
      const data = cached("taps"); limited = !!(data && data.truncated);
      groups = [{id:"taps",title:t("Taps"),items:(data && data.taps || []).filter(item => item.name.toLowerCase().includes(query)).map(item => ({id:model.id(item.name),title:item.name,subtitle:t("{trust}, formulae: {formulae}, casks: {casks}",{trust:item.official ? t("Official") : item.trusted ? t("Trusted") : t("Not trusted"),formulae:item.formula_count,casks:item.cask_count}),actions:item.official ? ["activate"] : ["activate","remove",item.trusted ? "untrust" : "trust"],icon:{symbol:"externaldrive"}}))}];
      actions = [c.itemAction({id:"activate",title:t("Browse Tap"),default:true}),c.itemAction({id:"remove",title:t("Remove Tap")}),c.itemAction({id:"trust",title:t("Trust Tap")}),c.itemAction({id:"untrust",title:t("Untrust Tap")})];
      content.push(c.row({id:"tap-controls",content:[c.textField({id:"tap-name",title:t("Add Tap"),placeholder:t("owner/repository"),value:s.tap}),...(model.tapValid(s.tap) ? [buttons("add-tap-controls",[["add-tap",t("Add Tap")]])] : [])]}));
      empty = s.read ? t("Loading taps…") : data ? t("No matching taps.") : t("Taps are unavailable. Refresh to retry.");
    } else if (s.screen === "adopt") {
      const data = cached("adoption"); limited = !!(data && data.truncated);
      content.push(c.choiceField({id:"adoption-filter",title:t("Apps"),choices:["available","ignored"],choiceTitles:[t("Available"),t("Ignored")],value:s.adoptionFilter}));
      groups = model.grouped(adoptionRows().filter(item => item.ignored === (s.adoptionFilter === "ignored") && (item.name + " " + item.cask).toLowerCase().includes(query)),item => item.confidence).map(group => Object.assign(group,{items:group.items.map(item => ({id:item.id,title:item.name,subtitle:subtitle([item.cask,item.version],item.reason),actions:item.ignored ? ["activate","restore"] : item.confidence === "cannot" ? ["ignore"] : ["activate","ignore"],icon:model.appIcon(item.bundle_id,"app.badge")}))}));
      actions = [c.itemAction({id:"activate",title:t("Open"),default:true}),c.itemAction({id:"ignore",title:t("Ignore App")}),c.itemAction({id:"restore",title:t("Restore App")})];
      empty = s.read ? t("Finding existing Apps…") : data ? t("No matching adoptable Apps.") : t("App discovery is unavailable. Refresh to retry.");
    }
    const rows = groups.flatMap(group => group.items), start = e.type === "load_range" && e.collection === collectionID() ? Math.max(0,Math.min(rows.length,e.start || 0)) : 0;
    const count = e.type === "load_range" ? Math.max(1,Math.min(600,e.count || 80)) : 80;
    content.push(c.text({id:"result-count",text:limited ? t("Results: {count} (partial)",{count:rows.length}) : t("Results: {count}",{count:rows.length}),style:{color:"secondary",fontSize:11}}));
    const headers = groups.filter(group => group.items.length).map(group => c.section({id:group.id,title:group.title,count:group.items.length}));
    content.push(c.list({id:collectionID(),rows:10,total:rows.length,start,items:windowItems(rows,start,count),sections:headers.length ? headers : undefined,actions,emptyText:empty}));
    if (limited) content.push(c.text({id:"partial",text:t("Result limit reached. Upgrades on this page only include the packages shown."),style:{color:"secondary"}}));
  } else if (s.screen === "details") {
    const item = detailItem();
    if (item) {
      content.push(c.text({id:"package-title",text:model.text(item.title || item.name),style:{fontSize:20,fontWeight:"semibold"}}));
      content.push(c.text({id:"package-description",text:model.text(item.description || item.name)}));
      content.push(literal("package-metadata",[item.kind === "cask" ? t("Cask") : t("Formula"),item.tap && t("Tap: {name}",{name:item.tap}),item.installed_version && t("Installed: {version}",{version:item.installed_version}),item.version && t("Available: {version}",{version:item.version}),item.pinned && t("Pinned"),item.disabled && t("Disabled"),item.deprecated && t("Deprecated"),item.auto_updates && t("Updates itself"),item.homepage && t("Homepage: {url}",{url:item.homepage}),item.dependencies && item.dependencies.length && t("Dependencies: {names}",{names:item.dependencies.join(t(", "))})].filter(Boolean).join("\n"),t("Details")));
      const primary = model.primary(item), actions = [];
      if (["install","upgrade"].includes(primary)) actions.push([primary,primary === "install" ? t("Install") : t("Upgrade")],["preview",t("Preview Changes")]);
      if (item.isInstalled) actions.push([item.pinned ? "unpin" : "pin",item.pinned ? t("Unpin") : t("Pin")],["uninstall",t("Uninstall")]);
      actions.push(["raw-output",t("Raw Output")]);
      content.push(buttons("package-actions",actions));
    }
  } else if (s.screen === "tap-details") {
    const result = cached("tap-details"), tap = result && (result.taps || []).find(item => s.detail && item.name === s.detail.tap);
    if (tap) {
      content.push(c.text({id:"tap-title",text:model.text(tap.name),style:{fontSize:20,fontWeight:"semibold"}}));
      const items = model.packages({operation:"search",packages:tap.packages || []},cached("inventory"));
      const start = e.type === "load_range" && e.collection === collectionID() ? Math.max(0,Math.min(items.length,e.start || 0)) : 0;
      const count = e.type === "load_range" ? Math.max(1,Math.min(600,e.count || 80)) : 80;
      const rows = items.map(item => ({id:model.id(model.key(item)),title:item.name,subtitle:item.isInstalled ? t("Installed") : undefined,actions:model.actions(item),icon:model.packageIcon(item)}));
      content.push(c.list({id:collectionID(),rows:10,total:rows.length,start,items:windowItems(rows,start,count),emptyText:t("This tap has no listed packages."),actions:[c.itemAction({id:"activate",title:t("Open"),default:true}),c.itemAction({id:"details",title:t("Show Details")}),c.itemAction({id:"uninstall",title:t("Uninstall")}),c.itemAction({id:"pin",title:t("Pin")}),c.itemAction({id:"unpin",title:t("Unpin")}),c.itemAction({id:"preview",title:t("Preview Changes")})]}));
      if (tap.truncated) content.push(c.text({id:"partial-tap",text:t("The tap package listing is partial.")}));
    }
  } else if (s.screen === "preview") {
    const result = cached("preview");
    content.push(c.text({id:"preview-title",text:model.text(s.preview && s.preview.title || t("Preview")),style:{fontSize:17,fontWeight:"semibold"}}));
    if (result) {
      content.push(literal("preview-output",[s.preview && s.preview.adoption ? t("Homebrew would manage {app} as the cask {cask}.",{app:s.preview.adoption,cask:result.name || ""}) : t(result.summary || ""),result.stdout,result.stderr,...(result.warnings || [])].filter(Boolean).join("\n").slice(-12000),t("Homebrew Preview")));
      if (!s.read && result.succeeded && result.available !== false && (s.preview.task || result.target)) content.push(buttons("preview-actions",[["confirm-preview",s.preview.adoption ? t("Adopt") : t("Continue")]]));
    }
  } else if (s.screen === "task") {
    content.push(c.text({id:"task-title",text:model.text(s.taskTitle),style:{fontSize:17,fontWeight:"semibold"}}));
    const result = s.taskResult;
    content.push(c.text({id:"task-status",text:model.text(s.running ? s.stopping ? t("Stopping…") : t("Running…") : s.waiting ? s.admitted ? t("Starting…") : s.catalogRefresh ? t("Starting update…") : t("Waiting for confirmation…") : result ? [outcomeText(result),reasonText(result.reason)].filter(Boolean).join("\n") : t("Task status is unavailable.")),style:{color:"secondary"}}));
    content.push(literal("task-output",s.output || (s.waiting || s.running ? t("Waiting for output…") : result && result.outcome === "completed" ? t("Completed with no output.") : t("No output was produced.")),t("Output")));
    if (s.truncated) content.push(c.text({id:"output-limit",text:t("Showing the latest output; earlier text exceeded the display limit."),style:{color:"secondary"}}));
    if (!s.waiting && !s.running && s.catalogRefresh) content.push(buttons("task-controls",[["retry-catalog",t("Retry Update")],["local-catalog",t("Continue Without Updating")]]));
    else if (!s.waiting && !s.stopping) content.push(buttons("task-controls",s.running ? [["stop",t("Stop")]] : [["back",t("Back to {section}",{section:model.titles[model.sections.indexOf(s.returnTo && s.returnTo.section || s.section)]})]]));
  } else if (s.screen === "raw") {
    const result = cached("raw");
    if (result) {
      content.push(literal("raw-output",result.output || t("No output."),t("Homebrew Output")));
      content.push(c.text({id:"raw-status",text:t("Exit status {status}",{status:result.exit_status}),style:{color:"secondary"}}));
      if (result.output_truncated) content.push(c.text({id:"raw-partial",text:t("Homebrew output exceeded the size limit and was truncated.")}));
    }
  } else if (s.screen === "doctor") {
    content.push(c.choiceField({id:"report",title:t("Report"),choices:["doctor","config","version"],choiceTitles:[t("Doctor"),t("Config"),t("Version")],value:s.report}));
    const result = cached("report");
    if (result) { content.push(literal("report-output",result.output || t("No output."),t("Homebrew Output"))); if (result.exit_status !== 0) content.push(c.text({id:"report-status",text:t("Exit status {status}",{status:result.exit_status})})); }
  } else if (s.screen === "update") {
    content.push(c.text({id:"update-title",text:t("Update Homebrew"),style:{fontSize:20,fontWeight:"semibold"}}));
    content.push(c.text({id:"update-help",text:t("Fetch the latest Homebrew, formula, cask and tap definitions. Installed packages are upgraded separately.")}));
    content.push(buttons("update-actions",[["update-catalog",t("Update")]]));
  } else if (s.screen === "cleanup") {
    content.push(c.text({id:"cleanup-title",text:t("Clean Up Homebrew"),style:{fontSize:20,fontWeight:"semibold"}}));
    content.push(c.text({id:"cleanup-help",text:t("Remove cached downloads older than 120 days, or review unused dependencies for removal.")}));
    content.push(buttons("cleanup-actions",[["cleanup",t("Clean Old Downloads")]]));
    if (!s.read) {
      const result = cached("autoremove");
      const empty = result && result.available === true && result.succeeded === true && result.complete === true &&
        result.no_op === true && Array.isArray(result.packages) && result.packages.length === 0;
      const ready = autoremoveReady(result);
      const status = empty ? t("No unused dependencies to remove.") : ready ?
        result.packages.length === 1 ? t("1 unused dependency can be removed.") : t("{count} unused dependencies can be removed.",{count:result.packages.length}) :
        t("Unused dependencies could not be checked. Refresh to retry.");
      content.push(c.text({id:"cleanup-status",text:status,style:{color:"secondary"}}));
      if (ready) content.push(buttons("autoremove-actions",[["autoremove",t("Remove Unused Dependencies")]]));
    }
  }
  if (upgradeError || s.error) content.push(c.text({id:"error",text:model.text(upgradeError || s.error),style:{color:"red"}}));
  if (clipped) content.push(c.text({id:"display-limit",text:t("Showing the latest output; earlier text exceeded the display limit."),style:{color:"secondary"}}));
  if (s.read) { sources.push(spinnet.tools.read.source(s.read.id,s.read.input,{deliver:true})); content.push(buttons("cancel-controls",[["cancel-read",t("Cancel")]])); }
  if (busy()) sources.push(spinnet.activities.list.source("brew-activities",{every:1,deliver:true}));
  const page = {id:pageID(),title:"Homebrew",resizable:{minWidth:720,minHeight:440},content};
  if (sources.length) page.sources = sources;
  const ids = [];
  function collect(nodes) { for (const node of nodes) { ids.push(node.id); if (node.content) collect(node.content); } }
  collect(content);
  const resets = [...new Set(reset)].filter(id => ids.includes(id));
  if (resets.length) page.reset = resets;
  return spinnet.ui.showPage(spinnet.ui.page(page),{state:s,operation});
})()
