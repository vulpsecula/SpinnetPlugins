-- Everything this Plugin asks of Finder. Finder holds a script to the script's
-- own file access, which is none, so a folder is named step by step from its
-- disk or from home, never by a file reference.

-- Shows a folder in the front Finder window, or in a new one. `diskName` is
-- "~" for home and empty for the startup disk. Answers false when Finder does
-- not show the folder under these names, such as a hidden one or a link.
on showFolder(diskName, folderNames)
	with timeout of 5 seconds
		tell application id "com.apple.finder"
			try
				if diskName is "~" then
					set here to home
				else if diskName is "" then
					set here to startup disk
				else
					set here to disk diskName
				end if
				repeat with folderName in folderNames
					set here to folder (contents of folderName) of here
				end repeat
			on error number errorNumber
				if errorNumber is in {-1728, -1719, -1700} then return false
				error number errorNumber
			end try
			if (count Finder windows) is 0 then
				make new Finder window to here
			else
				set target of front Finder window to here
			end if
			activate
		end tell
	end timeout
	return true
end showFolder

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

-- The front window's folder, or the desktop. Windows such as Computer show no
-- folder.
on currentFolderLink()
	try
		with timeout of 3 seconds
			tell application id "com.apple.finder" to return URL of (get insertion location)
		end timeout
	on error number -1728
		return missing value
	end try
end currentFolderLink
