# Fix B: Shorten the Envelope Sender

Use this route when the default domain cannot change and one system sends most of the mail that falls back. It is the route validated here.

The aim is an envelope sender that is short enough to fit, or one that is already on an accepted domain of your tenant.

## Find the system that uses up the limit

Look at the forwards that were delivered in the 24 hours before the first failure, because those used up the limit. This command counts them by sender for one external address:

```powershell
Get-MessageTraceV2 -RecipientAddress 'cases@example.com' -Status Delivered -ResultSize 5000 |
    Group-Object SenderAddress | Sort-Object Count -Descending | Format-Table Count, Name -AutoSize
```

Without dates, it reads the last 48 hours. Add `-StartDate` and `-EndDate` to read the 24 hours before the first failure. Not every delivered forward falls back, so check the `Return-Path` of the senders at the top of the list. In the validated run, one system was behind most of them.

## Worked example: Salesforce

Salesforce documents that either of two settings changes the envelope sender to a long address on `bnc.salesforce.com`. While one of them is on, Salesforce mail that arrives in a forwarding mailbox falls back to the default domain when it is forwarded.

Turn off both settings, because either one is enough to keep the long address.

1. In Salesforce Setup, search for **Deliverability** and open it.
2. Clear **Activate bounce management**.
3. Clear **Enable compliance with standard email security mechanisms**.
4. Save.

Salesforce documents that the return path is then the email address of the sender. If that address is on an accepted domain of your tenant, the forward is not rewritten at all, as observed in the validated run.

### Before you turn them off

- **SPF and DKIM.** After the change, the envelope sender is on your domain, so the SPF record of that domain must include `_spf.salesforce.com`. A DKIM key in Salesforce for the same domain is worth having as well, and it is the solution Salesforce prefers for mail authentication. Check every domain that Salesforce sends as, not only the main one.
- **Bounce tracking.** With bounce management off, bounces go directly to the sender, and Salesforce does not process them. Ask whether anyone uses bounce management before you turn it off.
- **Sandbox test.** Test in a sandbox first, and set its access level to **All email**. New sandboxes send system email only.

A DKIM key on its own does not fix this problem, because it does not change the length of the envelope sender.

## Other systems

The same check applies to any service that sends with a long tracking address, such as a bulk mail service. Look for a setting called custom return path, custom bounce domain or MAIL FROM domain. A shorter address helps only if it fits in the room that Step 1 of the README shows. No other system was tested here.

## Confirm it

1. Send a new message from the system and check that its `Return-Path` is the address you expect.
2. Repeat the extended report from [02-confirm-the-cause.md](02-confirm-the-cause.md). `return_path` should no longer be on your onmicrosoft.com domain. It is the original envelope sender if that address is on an accepted domain of your tenant, and an address on the domain of the mailbox if it is not.
3. Run `Get-OnmicrosoftLimitFailure.ps1` from the second day after the change.

## References

- [Salesforce Help article 000381292, on SPF and DKIM alignment](https://help.salesforce.com/s/articleView?id=000381292&type=1)
- [Enable Email Bounce Handling (Salesforce Help)](https://help.salesforce.com/s/articleView?id=sales.emailadmin_bounce_enable.htm&type=5)
- [Sender Policy Framework and Salesforce SPF Records (Salesforce Help)](https://help.salesforce.com/s/articleView?id=000382664&type=1)
- [Guidelines for Configuring Deliverability Settings (Salesforce Help)](https://help.salesforce.com/s/articleView?id=sales.emailadmin_deliverability.htm&type=5)
