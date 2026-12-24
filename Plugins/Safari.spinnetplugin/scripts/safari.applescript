-- Everything this Plugin asks of Safari: the front tab's title and address,
-- new tabs and the Reading List. Never a page's content.

on currentPage()
	with timeout of 3 seconds
		tell application id "com.apple.Safari"
			if (count documents) is 0 then return missing value
			tell front document to return {|title|:name, |link|:URL}
		end tell
	end timeout
end currentPage

on openTab()
	with timeout of 3 seconds
		tell application id "com.apple.Safari"
			if (count documents) is 0 then
				make new document
			else
				tell front window to set current tab to (make new tab)
			end if
			activate
		end tell
	end timeout
end openTab

on repeatTab()
	with timeout of 3 seconds
		tell application id "com.apple.Safari"
			if (count documents) is 0 then return false
			set pageLink to URL of front document
			if pageLink is missing value then return false
			tell front window to set current tab to (make new tab with properties {URL:pageLink})
		end tell
	end timeout
	return true
end repeatTab

on saveForLater(pageLink, pageTitle)
	with timeout of 3 seconds
		tell application id "com.apple.Safari" to add reading list item pageLink with title pageTitle
	end timeout
end saveForLater
