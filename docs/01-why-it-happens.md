# Why It Happens

The failures come from two documented behaviours of Exchange Online: how it rewrites the sender of a forward, and how it limits mail from onmicrosoft.com.

## Forwarding rewrites the envelope sender

Every message has two sender addresses. The From address is the one people see. The envelope sender, also called MAIL FROM or Return-Path, is the one mail servers use for bounces and for SPF.

When Exchange Online forwards a message to an external address, the Sender Rewriting Scheme (SRS) replaces the envelope sender, so that SPF can pass at the destination. The From address stays the same. Microsoft documents this form for mailbox forwarding and Inbox rules that redirect:

```
<mailbox>+SRS=<hash>=<timestamp>=<sender domain>=<sender name>@<mailbox domain>
```

This address is on the domain of the forwarding mailbox, so with a custom domain it causes no problem.

## The 64 character rule

If the part before the @ would be longer than 64 characters, Exchange Online uses a different form:

```
bounces+SRS=<hash>=<timestamp>@<default accepted domain>
```

The domain is now the default domain of the tenant, whatever domain the mailbox uses. In a tenant where nobody changed the default, that is the initial onmicrosoft.com domain.

In the example on Microsoft Learn, the hash has 5 characters and the timestamp has 2, so the fixed parts take 15. That leaves this much room:

```
64 - 15 - <length of the mailbox name> = room for the sender address, not counting the @
```

A mailbox called `support` leaves 42 characters. Most personal addresses fit, but the addresses that systems create to track bounces are often too long. The length of the hash is taken from that one example, so treat a result within a few characters of the limit as uncertain.

## Mail flow rules that redirect

Redirects by mail flow rules always use the default domain, whatever the length:

```
bouncesEtr+SRS=<hash>=<timestamp>=<sender domain>=<sender name>@<default accepted domain>
```

While the default is an onmicrosoft.com domain, every redirect rewritten this way counts toward the limit. The scripts here do not read mail flow rules. Step 1 of the README has a command that lists them. This case was not tested.

## The limit on onmicrosoft.com

Microsoft limits mail sent from the onmicrosoft.com domains of a tenant to 100 external recipients in a rolling window of 24 hours. The limit applies to the whole tenant. Messages over the limit are rejected with `550 5.7.236`. Microsoft lists this text for the error:

```
Your message can't be sent because your tenant has exceeded its daily limit for sending email to external recipients from your tenant's onmicrosoft.com domains
```

A forward that falls back uses one of those 100. Once they are gone, forwards that fall back are rejected until earlier ones are more than 24 hours old. This affects forwards from every sender whose address is too long, so the failures can look random even when a few systems used up most of the limit.

## What is not rewritten

In the validated run, forwards whose envelope sender was already on an accepted domain of the tenant were not rewritten, and so did not count toward the limit. This is observed behaviour. It fits Microsoft's statement that the rewriting is there to prevent spoofing of unverified domains.

Microsoft also documents one exception: mail that goes out through the relay pool is not rewritten.

## References

- [Sender Rewriting Scheme (SRS) in Microsoft 365](https://learn.microsoft.com/en-us/exchange/reference/sender-rewriting-scheme)
- [Exchange Online limits](https://learn.microsoft.com/en-us/office365/servicedescriptions/exchange-online-service-description/exchange-online-limits)
- [Email nondelivery reports and SMTP errors in Exchange Online](https://learn.microsoft.com/en-us/troubleshoot/exchange/email-delivery/ndr/non-delivery-reports-in-exchange-online)
- [Limiting Onmicrosoft Domain Usage for Sending Emails (Exchange Team Blog)](https://techcommunity.microsoft.com/blog/exchange/limiting-onmicrosoft-domain-usage-for-sending-emails/4446167)
