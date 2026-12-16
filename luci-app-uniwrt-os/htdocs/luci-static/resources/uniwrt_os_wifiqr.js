'use strict';

function encodeField(value) {
	return encodeURIComponent(value).replace(/[!'()*]/g, function(ch) {
		return '%' + ch.charCodeAt(0).toString(16).toUpperCase();
	});
}

return {
	createPayload: function(ssid, key, hidden) {
		var payload = 'WIFI:';

		if (key)
			payload += 'T:WPA;';

		payload += 'S:' + encodeField(ssid) + ';';

		if (hidden)
			payload += 'H:true;';

		if (key)
			payload += 'P:' + encodeField(key) + ';';

		return payload + ';';
	}
};
