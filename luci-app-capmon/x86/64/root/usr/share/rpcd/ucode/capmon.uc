'use strict';

import { popen } from 'fs';

const CLI = '/usr/sbin/capmon';
const MAX_REPLY = 4194304;

function shq(s) {
	return "'" + replace('' + s, /'/g, "'\\''") + "'";
}

function cmdline(argv) {
	return join(' ', map(argv, function(a) { return shq(a); }));
}

function run_cli(argv) {
	let args = [CLI];
	for (let arg in argv)
		push(args, arg);
	let proc = popen(cmdline(args) + ' </dev/null 2>/dev/null');
	if (!proc)
		return { out: '', code: 127 };
	let out = proc.read(MAX_REPLY) || '';
	let code = proc.close();
	return { out: out, code: code };
}

function run_cli_stdin(argv, data) {
	let args = [CLI];
	for (let arg in argv)
		push(args, arg);
	let proc = popen(cmdline(args) + ' >/dev/null 2>&1', 'w');
	if (!proc)
		return 127;
	proc.write(data);
	return proc.close();
}

function json_reply(argv) {
	let result = run_cli(argv);
	let reply = null;
	try {
		reply = json(result.out);
	}
	catch (e) {
		reply = null;
	}
	return type(reply) == 'object' ? reply : { error: 'failed' };
}

function map_rc(code) {
	if (code == 0)
		return { result: true };
	if (code == 3)
		return { error: 'not_configured' };
	if (code == 5)
		return { error: 'auth' };
	if (code == 6)
		return { error: 'offline' };
	if (code == 7)
		return { error: 'server' };
	if (code == 8)
		return { error: 'bad_data' };
	if (code == 9)
		return { error: 'not_synced' };
	if (code == 10)
		return { error: 'too_many' };
	if (code == 12)
		return { error: 'app_disabled' };
	if (code == 13)
		return { error: 'tls' };
	if (code == 14)
		return { error: 'insecure' };
	if (code == 15)
		return { error: 'bad_backup' };
	if (code == 16)
		return { error: 'token_required' };
	return { error: 'failed' };
}

function valid_mac(mac) {
	return type(mac) == 'string' &&
		match(lc(mac), /^[0-9a-f][0-9a-f]:[0-9a-f][0-9a-f]:[0-9a-f][0-9a-f]:[0-9a-f][0-9a-f]:[0-9a-f][0-9a-f]:[0-9a-f][0-9a-f]$/) != null;
}

function mac_arg(args) {
	let mac = lc(args.mac || '');
	return valid_mac(mac) ? mac : null;
}

function enabled_arg(args) {
	return args.enabled == '0' || args.enabled == '1' ? args.enabled : null;
}

return {
	capmon: {
		get: {
			call: function(request) {
				return json_reply(['json']);
			}
		},
		reset: {
			call: function(request) {
				return map_rc(run_cli(['reset']).code);
			}
		},
		sync: {
			call: function(request) {
				return map_rc(run_cli(['syncnow']).code);
			}
		},
		server_get: {
			call: function(request) {
				return json_reply(['server-get']);
			}
		},
		server_set: {
			args: { url: '', token: '', router_id: '', pin: '' },
			call: function(request) {
				let args = request.args;
				let code = run_cli_stdin(
					['server-set', args.url || '', args.router_id || '', args.pin || ''],
					args.token || '');
				return code == 1 ? { error: 'invalid input' } : map_rc(code);
			}
		},
		server_enable: {
			args: { enabled: '' },
			call: function(request) {
				let enabled = enabled_arg(request.args);
				if (enabled == null)
					return { error: 'invalid input' };
				return map_rc(run_cli(['server-enable', enabled]).code);
			}
		},
		app_enable: {
			args: { enabled: '' },
			call: function(request) {
				let enabled = enabled_arg(request.args);
				if (enabled == null)
					return { error: 'invalid input' };
				return map_rc(run_cli(['app-enable', enabled]).code);
			}
		},
		ntfy_get: {
			call: function(request) {
				return json_reply(['ntfy-get']);
			}
		},
		ntfy_enable: {
			args: { enabled: '' },
			call: function(request) {
				let enabled = enabled_arg(request.args);
				if (enabled == null)
					return { error: 'invalid input' };
				return map_rc(run_cli(['ntfy-enable', enabled]).code);
			}
		},
		ntfy_reset: {
			call: function(request) {
				return map_rc(run_cli(['ntfy-reset']).code);
			}
		},
		plan_set: {
			args: { mac: '', name: '', limit: '', period: '', enabled: '', speed: '' },
			call: function(request) {
				let args = request.args;
				let mac = mac_arg(args);
				if (mac == null)
					return { error: 'invalid mac address' };
				let enabled = args.enabled == '0' || args.enabled == 'false' ? '0' : '1';
				let code = run_cli(['plan-set', mac, args.name || '', args.limit || '',
					args.period || '', enabled, args.speed || '']).code;
				return code == 1 ? { error: 'invalid input' } : map_rc(code);
			}
		},
		plan_del: {
			args: { mac: '' },
			call: function(request) {
				let mac = mac_arg(request.args);
				if (mac == null)
					return { error: 'invalid mac address' };
				return map_rc(run_cli(['plan-del', mac]).code);
			}
		},
		plan_reset: {
			args: { mac: '' },
			call: function(request) {
				let mac = mac_arg(request.args);
				if (mac == null)
					return { error: 'invalid mac address' };
				return map_rc(run_cli(['qreset', mac]).code);
			}
		},
		export: {
			call: function(request) {
				return json_reply(['export-json']);
			}
		},
		import: {
			call: function(request) {
				return map_rc(run_cli(['import']).code);
			}
		},
		check_update: {
			call: function(request) {
				return json_reply(['check-update']);
			}
		}
	}
};
