(() => {
  const t = spinnet.localized;
  const run = (script, handler, ...values) => spinnet.apps.runScript({script, handler, arguments: values});
  const noPage = () => spinnet.ui.toast(t("No page is open in Google Chrome."));

  switch (commandID) {
    case "chrome.copy-link": {
      const page = openPage();
      if (!page) return noPage();
      spinnet.clipboard.write({text: page.link});
      return spinnet.ui.toast(t("Link copied."));
    }
    case "chrome.copy-markdown-link": {
      const page = openPage();
      if (!page) return noPage();
      spinnet.clipboard.write({text: markdownLink(page)});
      return spinnet.ui.toast(t("Markdown link copied."));
    }
    case "chrome.open-in-browser": {
      const browser = typeof input === "string" ? input.trim() : "";
      if (!browser) return spinnet.ui.toast(t("Choose a browser for Open in Another Browser first."));
      const page = openPage();
      if (!page) return noPage();
      if (!/^https?:/i.test(page.link)) return spinnet.ui.toast(t("Only web pages can open in another browser."));
      spinnet.open.url({url: page.link, application: browser});
      return null;
    }
    case "chrome.new-tab":
      run("chrome-open", "openTab");
      return null;
    case "chrome.new-incognito-window":
      run("chrome-open", "openIncognitoWindow");
      return null;
    case "chrome.duplicate-tab": return run("chrome", "repeatTab") ? null : noPage();
    case "chrome.reload": return run("chrome", "reloadTab") ? null : noPage();
    case "chrome.back": return run("chrome", "goBackward") ? null : noPage();
    case "chrome.forward": return run("chrome", "goOnward") ? null : noPage();
    default:
      throw new Error("Unknown Google Chrome Command " + commandID);
  }

  /** The front tab as {title, link}, or null while there is no page. */
  function openPage() {
    const page = run("chrome", "currentPage");
    return page && typeof page.link === "string" && page.link ? page : null;
  }

  function markdownLink(page) {
    const title = (typeof page.title === "string" ? page.title : "").replace(/\s+/g, " ").trim();
    const link = page.link.replace(/[\s()<>]/g, character => "%" + character.charCodeAt(0).toString(16).toUpperCase().padStart(2, "0"));
    return "[" + (title || page.link).replace(/[\\\[\]]/g, "\\$&") + "](" + link + ")";
  }
})()
