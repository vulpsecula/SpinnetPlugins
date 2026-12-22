// SPDX-License-Identifier: MIT
(() => {
  const ui = spinnet.ui, c = ui.components, t = spinnet.localized;
  const s = state || {mode: "manual", minutes: "30", screen: "coffee"};
  const canStart = commandID !== "coffee.activities";
  const canReadApp = ["coffee.open", "coffee.app"].includes(commandID);
  if (event && event.values) {
    if (["manual", "duration", "app_alive"].includes(event.values.mode)) s.mode = event.values.mode;
    if (typeof event.values.minutes === "string") s.minutes = event.values.minutes;
  }
  function start(reset) {
    let request = {mode: "manual"};
    if (s.mode === "duration") {
      if (!/^\d+$/.test(s.minutes.trim()) || Number(s.minutes) < 1 || Number(s.minutes) > 1440)
        return page(t("Enter a whole number of minutes from 1 to 1440."));
      request = {mode: "duration", seconds: Number(s.minutes) * 60};
    }
    if (s.mode === "app_alive") {
      let app;
      try { app = spinnet.apps.frontmost(); }
      catch (error) {
        if (error.code !== "capability_denied") throw error;
        return page(t("Keep Awake cannot read the current App. Grant Identify the App in Front in Privacy & Permissions, or choose another mode."));
      }
      if (!app) return page(t("No App in front. Switch to an App and try again."));
      request = {mode: "app_alive", target: app.target};
    }
    return page(undefined, spinnet.system.keepAwake.operation(request, {id: "start", notify: true, closesView: true}), reset);
  }
  function activities(toast, operation) {
    s.screen = "activities";
    const content = [
      c.activityList({id: "held", emptyText: t("No active Keep Awake sessions")}),
      c.text({id: "activity-help", text: t("Keep Awake continues after this view closes. Stop a session here or from Spinnet’s Status Item.")})
    ];
    if (canStart) content.push(c.actions({id: "activity-controls", actions: [c.button({id: "back", title: t("New Session")})]}));
    return ui.showPage(ui.page({id: "activities", title: t("Keep Awake Activities"), content}), {state: s, toast, operation});
  }
  function page(toast, operation, reset) {
    s.screen = "coffee";
    const content = [
      c.choiceField({id: "mode", title: t("Keep Awake"), choices: ["manual", "duration"].concat(canReadApp ? ["app_alive"] : []),
        choiceTitles: [t("Until stopped"), t("For a duration")].concat(canReadApp ? [t("While current App runs")] : []), value: s.mode})
    ];
    if (s.mode === "duration") content.push(
      c.textField({id: "minutes", title: t("Duration in Minutes"), placeholder: "1–1440", value: s.minutes,
        status: t("Whole minutes, up to 24 hours")}));
    if (s.mode === "app_alive") content.push(
      c.text({id: "app-policy", text: t("Uses the App in front when you press Start. Switching Apps later does not change it. Requires Identify the App in Front access.")}));
    content.push(
      c.text({id: "scope", text: t("Keeps the Mac and display awake while idle. Manual sleep, closing the lid and critical battery still apply. Stop from Spinnet’s Status Item.")}),
      c.actions({id: "controls", actions: [c.button({id: "start", title: t("Start")}), c.button({id: "activities", title: t("Activities")})]})
    );
    return ui.showPage(ui.page({id: "coffee", title: t("Keep Awake"), reset, content}), {state: s, toast, operation});
  }
  if (event && event.type === "operation_finished") {
    if (event.view_closed) return null;
    const messages = {
      no_target: t("That App is no longer running. Switch to an App and start again."),
      capability_denied: t("Keep Awake’s access was denied or revoked. Check its permissions in Privacy & Permissions."),
      command_unavailable: t("Keep Awake was updated or is unavailable. Reopen Keep Awake and try again."),
      host_service_failed: t("Spinnet could not start Keep Awake.")
    };
    if (event.outcome === "succeeded") return activities();
    const message = messages[event.reason] || t("Could not complete that request. Check Spinnet’s message and try again.");
    return event.operation === "start" ? page(message) : activities(message);
  }
  if (event && event.type === "action_chosen") {
    if (event.action === "activities") return activities();
    if (event.action === "back") return page();
    if (event.action === "start" && canStart)
      return start();
  }
  if (event && event.type === "field_changed") return page();
  if (event === null || event.type === "called") {
    if (commandID === "coffee.manual") { s.mode = "manual"; return start(["mode"]); }
    if (commandID === "coffee.timed") { s.mode = "duration"; s.minutes = "30"; return start(["mode", "minutes"]); }
    if (commandID === "coffee.app") { s.mode = "app_alive"; return start(["mode"]); }
  }
  if (commandID === "coffee.activities") return activities();
  return page();
})();
