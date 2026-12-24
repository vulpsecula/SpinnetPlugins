-- Everything this Plugin asks of Spotify. Each handler is one Command's work.
-- Spotify reports a new value about 0.13 seconds after accepting it, and the
-- old one until then, so a change is read back up to five times.

on sendPlayPause()
	with timeout of 2 seconds
		tell application id "com.spotify.client" to playpause
	end timeout
end sendPlayPause

on sendPlay()
	with timeout of 2 seconds
		tell application id "com.spotify.client" to play
	end timeout
end sendPlay

on sendPause()
	with timeout of 2 seconds
		tell application id "com.spotify.client" to pause
	end timeout
end sendPause

on sendPrevious()
	with timeout of 2 seconds
		tell application id "com.spotify.client" to previous track
	end timeout
end sendPrevious

on playLink(trackLink)
	with timeout of 2 seconds
		tell application id "com.spotify.client" to play track trackLink
	end timeout
end playLink

on readVolume()
	with timeout of 2 seconds
		tell application id "com.spotify.client" to return {|volume|:sound volume}
	end timeout
end readVolume

on changeVolume(newVolume)
	with timeout of 2 seconds
		tell application id "com.spotify.client" to set sound volume to newVolume
		repeat with attempt from 1 to 5
			tell application id "com.spotify.client" to set observed to sound volume
			-- Spotify may round a volume it was given by one.
			if observed - newVolume <= 1 and newVolume - observed <= 1 then exit repeat
			if attempt < 5 then delay 0.1
		end repeat
	end timeout
	return {|volume|:observed}
end changeVolume

on adjustVolume(difference)
	with timeout of 2 seconds
		tell application id "com.spotify.client" to set current to sound volume
	end timeout
	set newVolume to current + difference
	if newVolume < 0 then set newVolume to 0
	if newVolume > 100 then set newVolume to 100
	return changeVolume(newVolume)
end adjustVolume

on toggleShuffle()
	with timeout of 2 seconds
		tell application id "com.spotify.client"
			set wanted to not shuffling
			set shuffling to wanted
		end tell
		repeat with attempt from 1 to 5
			tell application id "com.spotify.client" to set observed to shuffling
			if observed is wanted then exit repeat
			if attempt < 5 then delay 0.1
		end repeat
	end timeout
	return {|shuffling|:observed}
end toggleShuffle

on toggleRepeat()
	with timeout of 2 seconds
		tell application id "com.spotify.client"
			set wanted to not repeating
			set repeating to wanted
		end tell
		repeat with attempt from 1 to 5
			tell application id "com.spotify.client" to set observed to repeating
			if observed is wanted then exit repeat
			if attempt < 5 then delay 0.1
		end repeat
	end timeout
	return {|repeating|:observed}
end toggleRepeat

on adjustPosition(difference)
	with timeout of 2 seconds
		tell application id "com.spotify.client" to set wanted to (player position) + difference
		if wanted < 0 then set wanted to 0
		tell application id "com.spotify.client" to set player position to wanted
		repeat with attempt from 1 to 5
			tell application id "com.spotify.client" to set observed to player position
			if observed - wanted < 2 and wanted - observed < 2 then exit repeat
			if attempt < 5 then delay 0.1
		end repeat
	end timeout
	return {|position|:observed}
end adjustPosition

-- Sends Next at most once. It never infers an empty queue.
on nextTrack()
	with timeout of 1 seconds
		tell application id "com.spotify.client" to set isStopped to (player state is stopped)
		if isStopped then return {|outcome|:"stopped"}
		set trackBefore to currentTrackID()
		if trackBefore is missing value then return {|outcome|:"no_current_track"}
		try
			tell application id "com.spotify.client" to next track
			-- Spotify can publish its new track after acknowledging Next.
			delay 0.15
			set trackAfter to currentTrackID()
		on error number -1712
			return {|outcome|:"unconfirmed"}
		end try
	end timeout
	if trackAfter is missing value then return {|outcome|:"unconfirmed"}
	considering case
		if trackBefore is trackAfter then return {|outcome|:"unconfirmed"}
	end considering
	return {|outcome|:"changed"}
end nextTrack

on currentTrackID()
	try
		tell application id "com.spotify.client" to set trackID to id of current track
	on error number -1728
		return missing value
	end try
	if trackID is missing value or trackID is "" then return missing value
	return trackID as text
end currentTrackID
