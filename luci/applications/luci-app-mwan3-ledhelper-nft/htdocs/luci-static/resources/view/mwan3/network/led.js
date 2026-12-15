'use strict';
'require form';
'require fs';
'require view';
'require uci';
'require rpc';
'require ui';
'require network';
'require tools.widgets as widgets'

var callLEDs = rpc.declare({
    object: 'luci',
    method: 'getLEDs',
    expect: { '': {} }
});

return view.extend({
    load: function() {
        return Promise.all([
            callLEDs(),
            // load config mwan3
            fs.read('/etc/config/mwan3').catch(function(err) { return ''; })
        ]).then(function(data) {
            var mwan3Config = data[1];

            // parce ifaces mwan3 config
            var mwan3Interfaces = [];
            if (mwan3Config) {
                var lines = mwan3Config.split('\n');
                for (var i = 0; i < lines.length; i++) {
                    var line = lines[i].trim();
                    // uci writes 'name'; "name" and a bare name are valid too
                    var match = line.match(/^config\s+interface\s+(['"]?)([^'"\s]+)\1(\s|$)/);
                    if (match) {
                        mwan3Interfaces.push(match[2]);
                    }
                }
            }

            return [ data[0], mwan3Interfaces ];
        });
    },

    render: function(data) {
        var m, s, o;
        var leds = data[0];
        var mwan3Interfaces = data[1]; // get ifaces from mwan3 config

        m = new form.Map('mwan3_led', _('MWAN3 Ledhelper'), _('Flash led on link state.'));
        s = m.section(form.GridSection, 'led', null);
        s.anonymous = false;
        s.addremove = true;

        // filter NetworkSelect
        o = s.option(widgets.NetworkSelect, 'iface', _('Set interface'));
        o.exclude = s.section;
        o.nocreate = true;
        o.optional = true;
        //  filter interfaces
        o.filter = function(section_id, value) {
            return mwan3Interfaces.indexOf(value) !== -1;
        };

        o = s.option(form.ListValue, 'led_on', _('Select LED online'));
        Object.keys(leds).sort().forEach(function(name) {
            o.value(name);
        });
        o.value('', _('Exclude'));
        o.default = '';
        o.rmempty = true;

        o = s.option(form.ListValue, 'led_off', _('Select LED offline'));
        Object.keys(leds).sort().forEach(function(name) {
            o.value(name);
        });
	o.value('', _('Exclude'));
	o.default = '';
	o.rmempty = true;

        return m.render();
    }
});
