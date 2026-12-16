'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');

const source = fs.readFileSync(
	path.join(__dirname, '../luci-app-uniwrt-os/htdocs/luci-static/resources/uniwrt_os_wifiqr.js'),
	'utf8'
);
const wifiQr = new Function(source)();

assert.equal(
	wifiQr.createPayload('Guest', '', false),
	'WIFI:S:Guest;;'
);
assert.equal(
	wifiQr.createPayload('Lab;Net', 'p;ass%', true),
	'WIFI:T:WPA;S:Lab%3BNet;H:true;P:p%3Bass%25;;'
);
assert.equal(
	wifiQr.createPayload('Café', '!', false),
	'WIFI:T:WPA;S:Caf%C3%A9;P:%21;;'
);

console.log('Wi-Fi QR payload encoding passed');
