-- Everything this Plugin asks of Music. Each handler is one Command's work.

on togglePlayback()
	with timeout of 3 seconds
		tell application id "com.apple.Music" to playpause
	end timeout
end togglePlayback

on goToNext()
	set trackBefore to trackID()
	with timeout of 1 seconds
		tell application id "com.apple.Music" to next track
	end timeout
	return titleAfter(trackBefore)
end goToNext

on goToPrevious()
	set trackBefore to trackID()
	with timeout of 1 seconds
		tell application id "com.apple.Music" to previous track
	end timeout
	return titleAfter(trackBefore)
end goToPrevious

on readVolume()
	with timeout of 2 seconds
		tell application id "com.apple.Music" to return sound volume
	end timeout
end readVolume

on changeVolume(newVolume)
	with timeout of 2 seconds
		tell application id "com.apple.Music"
			set sound volume to newVolume
			return sound volume
		end tell
	end timeout
end changeVolume

-- Music reports a new value about 0.1 seconds after accepting it, and the old
-- one until then, so each toggle answers with what it set.
on toggleShuffle()
	with timeout of 2 seconds
		tell application id "com.apple.Music"
			set wanted to not shuffle enabled
			set shuffle enabled to wanted
		end tell
	end timeout
	return wanted
end toggleShuffle

-- Off, then every song, then this song, as Music's own button goes.
on cycleRepeat()
	with timeout of 2 seconds
		tell application id "com.apple.Music"
			if song repeat is off then
				set song repeat to all
				return "all"
			else if song repeat is all then
				set song repeat to one
				return "one"
			end if
			set song repeat to off
			return "off"
		end tell
	end timeout
end cycleRepeat

-- This is `favorited` since macOS 14 and `loved` before. The code is the same,
-- and a name one version lacks would stop the whole script from compiling.
on toggleFavorite()
	if trackTitle() is missing value then return missing value
	with timeout of 2 seconds
		tell application id "com.apple.Music"
			set wanted to not («property pLov» of current track)
			set «property pLov» of current track to wanted
		end tell
	end timeout
	return wanted
end toggleFavorite

-- Answers "added", "already" or "refused", or nothing without a track.
on addToLibrary()
	set trackKey to trackID()
	if trackKey is missing value then return missing value
	with timeout of 3 seconds
		tell application id "com.apple.Music"
			if exists (first track of library playlist 1 whose persistent ID is trackKey) then return "already"
			try
				duplicate current track to source 1
			on error number errorNumber
				if errorNumber is -1712 then error number errorNumber
				return "refused"
			end try
		end tell
	end timeout
	return "added"
end addToLibrary

-- Music has no current track while it is stopped.
on trackTitle()
	try
		with timeout of 1 seconds
			tell application id "com.apple.Music" to return name of current track
		end timeout
	on error number -1728
		return missing value
	end try
end trackTitle

on trackID()
	try
		with timeout of 1 seconds
			tell application id "com.apple.Music" to return persistent ID of current track
		end timeout
	on error number -1728
		return missing value
	end try
end trackID

-- Music names the old track until the new one starts. Previous Track may only
-- restart the same track, which never changes.
on titleAfter(trackBefore)
	repeat 8 times
		if trackID() is not trackBefore then exit repeat
		delay 0.1
	end repeat
	return trackTitle()
end titleAfter
