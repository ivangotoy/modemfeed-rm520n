# luci-app-smstools3

Web UI smstools3 for OpenWrt LuCI.

Note: If you use this app with modemmanager, please move or remove /etc/hotplug.d/tty/25-modemmanager-tty

SMS commands (Commands page): a command runs when an SMS from a listed root
phone number (written without "+") consists of exactly the configured command
text. Case matters; spaces and line breaks around the text are ignored. A
command entry with an empty command never runs.

<details>
   <summary>Screenshots</summary>
   
   ![](https://raw.githubusercontent.com/koshev-msk/modemfeed/master/luci/applications/luci-app-smstools3/screenshots/incoming.png)
   
   ![](https://raw.githubusercontent.com/koshev-msk/modemfeed/master/luci/applications/luci-app-smstools3/screenshots/outcoming.png)
   
   ![](https://raw.githubusercontent.com/koshev-msk/modemfeed/master/luci/applications/luci-app-smstools3/screenshots/push.png)
   
   ![](https://raw.githubusercontent.com/koshev-msk/modemfeed/master/luci/applications/luci-app-smstools3/screenshots/setup.png)
   
</details>
