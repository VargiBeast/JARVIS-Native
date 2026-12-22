# Call your phone from JARVIS

For conversational incoming/outgoing calls and SMS, see [Remote communication](REMOTE-COMMUNICATION.md). This page covers basic Twilio setup and greeting-only calls.

JARVIS makes a single outbound Twilio Voice call to your own phone. Answer to hear a fixed greeting spoken by Twilio. It does not stream conversations, record calls or use your Fish voice. The battery companion and its pairing code are unrelated. A call can incur Twilio charges.

## Set up once

1. Open [Twilio Console](https://console.twilio.com/). Choose the account that owns the sending number. Under Phone Numbers → Manage → Active Numbers, choose a number with **Voice** capability. Use its international number as **From**.
2. Use your own mobile as **To**. For Norway, enter +47 and the eight local digits. Do not type an international dialing prefix such as 00. The two numbers must differ.
3. On a trial, add your mobile under Phone Numbers → Manage → Verified Caller IDs and complete verification. Check [Voice Geographic Permissions](https://www.twilio.com/docs/voice/geo-permissions) for the destination country. Account, trial and country restrictions may still apply.
4. In the Mac app open **Settings → Phone calling**. Copy the live Account SID (starts with AC) and corresponding Auth Token from the Twilio account dashboard. Enter both numbers, then choose **Save in Keychain**. Keep your token out of chats, screenshots, commits and issues. If exposed, rotate it in Twilio.
5. Choose **Check connection**. This reads the sending number and Voice capability from Twilio. No call is placed and the destination is not sent. Success does not establish destination permissions, account balance or delivery.
6. Choose **Test call…**. Review the numbers and cost warning. Select Cancel to send nothing or Call to submit one request. You can also say or type “Call my phone” or use the composer menu. The same confirmation and one-minute cooldown apply to all three paths. If you get a timeout, inspect the call log before trying again.

## If the phone does not ring

| Result | What to check |
|---|---|
| 20003 / 401 | Match the live Account SID and Auth Token. Do not use test credentials or an API key SID. |
| From number missing, 21210 or 21212 | Check the account, country code, active number and Voice capability. |
| 21219 | [Verify the destination](https://www.twilio.com/docs/api/errors/21219) for trial calls. |
| 21215 | Check [country permissions](https://www.twilio.com/docs/api/errors/21215) and account restrictions. |
| Accepted or unknown | Check Twilio Console → Monitor → Logs → Calls for busy, failed, no answer or completed. An accepted request does not prove your mobile rang or you answered. Check Focus and unknown-caller filtering on the phone. |

Use **Edit** to replace the numbers or token. A blank token keeps the old token only for the same account. **Remove** deletes the Keychain record. Advanced users can still supply TWILIO_ACCOUNT_SID, TWILIO_AUTH_TOKEN, JARVIS_CALL_FROM and JARVIS_CALL_TO in a trusted launch environment. Saved settings take precedence. The settings check uses saved values. Do not put tokens into shell history.

[Twilio Call API](https://www.twilio.com/docs/voice/api/call-resource) · [Voice trials](https://www.twilio.com/docs/usage/trials/try-out-voice)
