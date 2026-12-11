# luci-app-smstools3

Web UI smstools3 for OpenWrt LuCI.

Note: If you use this app with modemmanager, please move or remove /etc/hotplug.d/tty/25-modemmanager-tty

SMS commands (Commands page): a command runs when an SMS from a listed root
phone number (written without "+") consists of exactly the configured command
text. Case matters; spaces and line breaks around the text are ignored. A
command entry with an empty command never runs. With a secret word set
(Commands page, Phone section; uci smstools3.@root_phone[0].secret), the SMS
must be the secret word, a space and the command; a sender number can be
spoofed, the secret cannot be guessed from it. The secret travels in clear
text, stays in the incoming SMS spool and on the Incoming page, and the
Telegram forwarding example sends it on with every received SMS.

User script (/etc/smstools3.user, edited on the "User Script" page): the
package creates it empty and never changes it. The example that forwards
received SMS to Telegram is /usr/share/luci-app-smstools3/smstools3.user;
if you copied it, copy it again after a package update to get its fixes.

<details>
   <summary>Screenshots</summary>
   
   ![](https://raw.githubusercontent.com/koshev-msk/modemfeed/master/luci/applications/luci-app-smstools3/screenshots/incoming.png)
   
   ![](https://raw.githubusercontent.com/koshev-msk/modemfeed/master/luci/applications/luci-app-smstools3/screenshots/outcoming.png)
   
   ![](https://raw.githubusercontent.com/koshev-msk/modemfeed/master/luci/applications/luci-app-smstools3/screenshots/push.png)
   
   ![](https://raw.githubusercontent.com/koshev-msk/modemfeed/master/luci/applications/luci-app-smstools3/screenshots/setup.png)
   
</details>
