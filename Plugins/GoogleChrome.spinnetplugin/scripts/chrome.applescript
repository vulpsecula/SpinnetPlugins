-- Everything this Plugin asks of Google Chrome: the front tab's title and
-- address, and new, repeated or moved-through tabs. Never a page's content.

on currentPage()
	with timeout of 3 seconds
		tell application id "com.google.Chrome"
			if (count windows) is 0 then return missing value
			tell active tab of front window to return {|title|:title, |link|:URL}
		end tell
	end timeout
end currentPage

on openTab()
	with timeout of 3 seconds
		tell application id "com.google.Chrome"
			if (count windows) is 0 then
				make new window
			else
				tell front window to make new tab
			end if
			activate
		end tell
	end timeout
end openTab

on openIncognitoWindow()
	with timeout of 3 seconds
		tell application id "com.google.Chrome"
			make new window with properties {mode:"incognito"}
			activate
		end tell
	end timeout
end openIncognitoWindow

on repeatTab()
	with timeout of 3 seconds
		tell application id "com.google.Chrome"
			if (count windows) is 0 then return false
			tell front window
				set pageLink to URL of active tab
				-- Chrome accepts only a tab by its number as a place.
				make new tab at after tab (active tab index) with properties {URL:pageLink}
			end tell
		end tell
	end timeout
	return true
end repeatTab

on reloadTab()
	with timeout of 3 seconds
		tell application id "com.google.Chrome"
			if (count windows) is 0 then return false
			reload active tab of front window
		end tell
	end timeout
	return true
end reloadTab

on goBackward()
	with timeout of 3 seconds
		tell application id "com.google.Chrome"
			if (count windows) is 0 then return false
			go back active tab of front window
		end tell
	end timeout
	return true
end goBackward

on goOnward()
	with timeout of 3 seconds
		tell application id "com.google.Chrome"
			if (count windows) is 0 then return false
			go forward active tab of front window
		end tell
	end timeout
	return true
end goOnward
