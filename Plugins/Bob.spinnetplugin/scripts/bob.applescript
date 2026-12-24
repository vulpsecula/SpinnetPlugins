-- Bob's documented `request` command: JSON in, JSON out.
on sendRequest(payload)
	with timeout of 3 seconds
		tell application id "com.hezongyidev.Bob" to return request payload
	end timeout
end sendRequest
