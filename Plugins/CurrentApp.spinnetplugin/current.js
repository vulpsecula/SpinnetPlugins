// MIT License, Copyright (c) 2026 Vulpsecula Software. See LICENSE.
(() => {
  const ui = spinnet.ui;
  const c = ui.components;
  const t = spinnet.localized;
  if (event && event.type === "operation_finished" && event.view_closed) return null;
  const previous = state || { app: null, preferred: "close" };
  const refresh = event && event.type === "action_chosen" && event.action === "refresh";
  const next = !event || event.type === "called"
    ? { app: spinnet.apps.frontmost(), preferred: commandID === "current.quit" ? "quit" : "close" } : previous;
  if (refresh) next.app = spinnet.apps.frontmost();
  const exits = next.app ? next.app.exits : [];
  let operation;
  if (event && event.type === "action_chosen" && event.action === "close" && exits.includes("close")) {
    operation = spinnet.apps.close.operation({ target: next.app.target },
      { id: "close", closesView: true, notify: true });
  }
  if (event && event.type === "action_chosen" && event.action === "quit" && exits.includes("quit")) {
    operation = spinnet.apps.quit.operation({ target: next.app.target, force: false },
      { id: "quit", closesView: true, notify: true });
  }
  if (event && event.type === "action_chosen" && event.action === "force" && exits.includes("force_quit")) {
    operation = spinnet.apps.quit.operation({ target: next.app.target, force: true },
      { id: "force", closesView: true, notify: true });
  }
  const actions = [];
  const preferred = next.preferred || "close";
  const ordinary = preferred === "quit" ? ["quit", "close"] : ["close", "quit"];
  for (const exit of ordinary) {
    if (exits.includes(exit)) actions.push(c.button({ id: exit, title: exit === "close"
      ? t("Close {app}'s Window", { app: next.app.name }) : t("Quit {app}", { app: next.app.name }) }));
  }
  const content = [c.text({ id: "target", text: next.app ? next.app.name : t("No App in front") })];
  if (next.app) content.push(c.text({ id: "bundle", text: next.app.bundle_id || t("No bundle ID") }));
  if (next.app && !exits.includes(preferred)) {
    content.push(c.text({ id: "preferred-status", text: preferred === "quit"
      ? t("Quit is unavailable for this App. Choose another option, or click Refresh.")
      : t("Close Window is unavailable for this App. Choose another option, or click Refresh.") }));
  }
  if (actions.length) content.push(c.actions({ id: "exits", actions }));
  if (exits.includes("force_quit")) {
    content.push(c.text({ id: "force-warning", text: t("Force Quit discards unsaved changes. Spinnet asks to confirm before quitting.") }));
    content.push(c.actions({ id: "force-exit", actions: [c.button({ id: "force", title: t("Force Quit {app}", { app: next.app.name }) })] }));
  }
  content.push(c.text({ id: "refresh-hint", text: t("This view stays on the App shown here. Click Refresh to load the App now in front.") }));
  content.push(c.actions({ id: "target-actions", actions: [c.button({ id: "refresh", title: t("Refresh") })] }));
  return ui.showPage(ui.page({
    id: "current", title: t("Current App"),
    content
  }), { state: next, operation });
})();
