(() => {
  const t = spinnet.localized;
  const run = (script, handler, ...values) => spinnet.apps.runScript({script, handler, arguments: values});
  const noPage = () => spinnet.ui.toast(t("No page is open in Safari."));

  switch (commandID) {
    case "safari.copy-link": {
      const page = openPage();
      if (!page) return noPage();
      spinnet.clipboard.write({text: page.link});
      return spinnet.ui.toast(t("Link copied."));
    }
    case "safari.copy-markdown-link": {
      const page = openPage();
      if (!page) return noPage();
      spinnet.clipboard.write({text: markdownLink(page)});
      return spinnet.ui.toast(t("Markdown link copied."));
    }
    case "safari.open-in-browser": {
      const browser = typeof input === "string" ? input.trim() : "";
      if (!browser) return spinnet.ui.toast(t("Choose a browser for Open in Another Browser first."));
      const page = openPage();
      if (!page) return noPage();
      if (!/^https?:/i.test(page.link)) return spinnet.ui.toast(t("Only web pages can open in another browser."));
      spinnet.open.url({url: page.link, application: browser});
      return null;
    }
    case "safari.new-tab":
      run("safari-open", "openTab");
      return null;
    case "safari.duplicate-tab": return run("safari", "repeatTab") ? null : noPage();
    case "safari.add-to-reading-list": {
      const page = openPage();
      if (!page) return noPage();
      if (!/^https?:/i.test(page.link)) return spinnet.ui.toast(t("Only web pages can go to the Reading List."));
      run("safari", "saveForLater", page.link, page.title || page.link);
      return spinnet.ui.toast(t("Added to Reading List."));
    }
    default:
      throw new Error("Unknown Safari Command " + commandID);
  }

  /** The front tab as {title, link}, or null while there is no page. */
  function openPage() {
    const page = run("safari", "currentPage");
    return page && typeof page.link === "string" && page.link ? page : null;
  }

  function markdownLink(page) {
    const title = (typeof page.title === "string" ? page.title : "").replace(/\s+/g, " ").trim();
    const link = page.link.replace(/[\s()<>]/g, character => "%" + character.charCodeAt(0).toString(16).toUpperCase().padStart(2, "0"));
    return "[" + (title || page.link).replace(/[\\\[\]]/g, "\\$&") + "](" + link + ")";
  }
})()
