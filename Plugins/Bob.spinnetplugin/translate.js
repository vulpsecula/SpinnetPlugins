(() => {
  // Bob owns clipboard, capture, input UI, and translation results. This
  // Plugin only sends Bob's documented `request` command, whose argument and
  // reply are JSON. The selection is read by the Host, which falls back to a
  // copy where Bob's own read often fails; Bob reads it itself only when the
  // Host cannot.
  const requests = {
    "bob.selection_translate": ["translate", "selectionTranslate"],
    "bob.snip_translate": ["translate", "snipTranslate"],
    "bob.input_translate": ["translate", "inputTranslate"],
    "bob.pasteboard_translate": ["translate", "pasteboardTranslate"],
    "bob.translate_text": ["translate", "translateText"],
    "bob.silent_selection_translate": ["translate", "silentSelectionTranslate"],
    "bob.silent_input_box_translate": ["translate", "silentInputBoxTranslate"],
    "bob.show_translate_window": ["translate", "showWindow"],
    "bob.snip_ocr": ["ocr", "snipOCR"],
    "bob.silent_snip_ocr": ["ocr", "snipOCR", {isSilent: true}],
    "bob.file_ocr": ["ocr", "fileOCR"],
    "bob.pasteboard_ocr": ["ocr", "pasteboardOCR"],
    "bob.show_ocr_window": ["ocr", "showWindow"]
  };
  const t = spinnet.localized;
  const maximumTextBytes = 128 * 1024;
  const toast = spinnet.ui.toast;
  const outdated = () => toast(t("This Bob version does not support the requested operation; update Bob and try again"));

  if (!requests[commandID]) throw new Error("Unknown Bob Command " + commandID);
  let [path, action, extra] = requests[commandID];

  let text = input;
  if (commandID === "bob.selection_translate") {
    // null means the Host could not read the selection, so Bob tries itself.
    const selection = requestHostService("selection.readText", { best_effort: true });
    if (typeof selection === "string") {
      action = selection.trim() ? "translateText" : "inputTranslate";
      text = selection;
    }
  }

  const body = Object.assign({action}, extra);
  if (action === "translateText") {
    if (typeof text !== "string" || !text.trim()) return toast(t("Set the text for Bob to translate."));
    if (utf8Length(text) > maximumTextBytes) return toast(t("Bob can translate up to 128 KiB of text at once."));
    body.text = text;
  }

  let reply;
  try {
    reply = spinnet.apps.runScript({script: "bob", handler: "sendRequest", arguments: [JSON.stringify({path, body})]});
  } catch (error) {
    // An older Bob does not know the command at all.
    if (error.code === "app_script_failed" && error.number === -1708) return outdated();
    throw error;
  }
  const refusal = refusalIn(reply);
  if (refusal) {
    // The request is this Plugin's own, so a parameter Bob does not know is
    // an operation its version lacks.
    if (refusal.code === "invalidParameter") return outdated();
    return refusal.message
      ? toast(t("Bob rejected the request: {message}", {message: String(refusal.message)}))
      : toast(t("Bob did not accept the request"));
  }
  return null;

  /** The failure Bob reports inside a successful reply. */
  function refusalIn(reply) {
    if (typeof reply !== "string") return null;
    try {
      const fields = JSON.parse(reply);
      return fields && typeof fields.error === "object" ? fields.error : null;
    } catch (_) { return null; }
  }

  function utf8Length(value) {
    let bytes = 0;
    for (const character of value) {
      const code = character.codePointAt(0);
      bytes += code < 0x80 ? 1 : code < 0x800 ? 2 : code < 0x10000 ? 3 : 4;
    }
    return bytes;
  }
})()
