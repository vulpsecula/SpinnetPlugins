-- Everything this Plugin asks of Finder. Finder holds a script to the script's
-- own file access, which is none: it refuses to make an alias, open or create
-- anything here. A `URL` is only text, so what to open goes back to Spinnet.

on selectedLinks()
	set links to {}
	with timeout of 3 seconds
		tell application id "com.apple.finder"
			repeat with anItem in (get selection)
				set end of links to URL of anItem
			end repeat
		end tell
	end timeout
	return links
end selectedLinks

-- The folder a new item would be made in: the front window's, or the desktop.
-- Windows such as Computer show no folder.
on currentFolderLink()
	try
		with timeout of 3 seconds
			tell application id "com.apple.finder" to return URL of (get insertion location)
		end timeout
	on error number -1728
		return missing value
	end try
end currentFolderLink
