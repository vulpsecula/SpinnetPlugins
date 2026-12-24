(() => {
  const t = spinnet.localized;
  const run = (handler, ...values) => spinnet.apps.runScript({script: "music", handler, arguments: values});
  const isVolume = value => Number.isInteger(value) && value >= 0 && value <= 100;
  const showVolume = value => spinnet.ui.toast(isVolume(value)
    ? t("Music volume: {volume}%.", {volume: value})
    : t("Volume change sent to Music, but the volume could not be confirmed."));
  const noTrack = () => spinnet.ui.toast(t("No current track. Choose a track in Music."));

  switch (commandID) {
    case "music.toggle":
      spinnet.apps.runScript({script: "music-open", handler: "togglePlayback"});
      return null;
    case "music.next":
    case "music.previous": {
      const title = run(commandID === "music.next" ? "goToNext" : "goToPrevious");
      return title ? spinnet.ui.toast(title) : noTrack();
    }
    case "music.volume-up":
    case "music.volume-down": {
      const current = run("readVolume");
      if (!isVolume(current)) return spinnet.ui.toast(t("Music volume could not be read. It was not changed."));
      const step = commandID === "music.volume-up" ? 5 : -5;
      return showVolume(run("changeVolume", Math.min(100, Math.max(0, current + step))));
    }
    case "music.volume": {
      const text = typeof input === "string" ? input.trim() : "";
      if (!/^(0|[1-9][0-9]?|100)$/.test(text)) return spinnet.ui.toast(t("Set Volume needs a whole number from 0 to 100."));
      return showVolume(run("changeVolume", Number(text)));
    }
    case "music.mute": {
      // Music's own mute sets the volume to 0, cannot undo that and always
      // reads as off, so the volume to return to is kept here.
      const current = run("readVolume");
      if (!isVolume(current)) return spinnet.ui.toast(t("Music volume could not be read. It was not changed."));
      if (current > 0) {
        spinnet.storage.set({key: "volume-before-mute", value: current});
        run("changeVolume", 0);
        return spinnet.ui.toast(t("Music muted."));
      }
      const before = spinnet.storage.get("volume-before-mute");
      run("changeVolume", isVolume(before) && before > 0 ? before : 50);
      return spinnet.ui.toast(t("Music unmuted."));
    }
    case "music.shuffle":
      return spinnet.ui.toast(run("toggleShuffle") ? t("Music shuffle is on.") : t("Music shuffle is off."));
    case "music.repeat": {
      const mode = run("cycleRepeat");
      if (mode === "all") return spinnet.ui.toast(t("Music repeats all songs."));
      if (mode === "one") return spinnet.ui.toast(t("Music repeats this song."));
      return spinnet.ui.toast(t("Music repeat is off."));
    }
    case "music.favorite": {
      const favorite = run("toggleFavorite");
      if (typeof favorite !== "boolean") return noTrack();
      return spinnet.ui.toast(favorite ? t("Added to Favorites.") : t("Removed from Favorites."));
    }
    case "music.add-to-library": {
      const outcome = run("addToLibrary");
      if (outcome === "added") return spinnet.ui.toast(t("Added to Library."));
      if (outcome === "already") return spinnet.ui.toast(t("Already in your Library."));
      return outcome === "refused" ? spinnet.ui.toast(t("Music could not add this track.")) : noTrack();
    }
    default:
      throw new Error("Unknown Music Command " + commandID);
  }
})()
