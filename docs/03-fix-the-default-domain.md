# Fix A: Use a Managed Custom Domain as the Default

This is the route Microsoft recommends. Forwards that are too long still fall back, but the fallback address is then on your own domain and does not count toward the onmicrosoft.com limit.

## Which domains can be the default

Microsoft documents that [the primary domain of a tenant](https://learn.microsoft.com/en-us/entra/identity/users/domains-manage#set-the-primary-domain-name-for-your-microsoft-entra-organization) can be any verified custom domain that is not federated. Every domain in Microsoft Entra ID has one of two authentication types:

| Authentication type | Who signs users in | Can it be the default? |
| --- | --- | --- |
| `Managed` | Microsoft Entra ID | Yes, once it is verified |
| `Federated` | An outside identity provider | No |

Each domain has its own authentication type. A tenant that uses an outside identity provider can still have a managed domain, and that one can be the default.

## Find a domain that qualifies

This needs the Microsoft Graph PowerShell SDK and changes nothing:

```powershell
Connect-MgGraph -Scopes "Domain.Read.All" -ContextScope Process
Get-MgContext | Select-Object TenantId, Account | Format-List
Get-MgDomain | Format-Table Id, AuthenticationType, IsVerified, IsDefault, IsInitial -AutoSize
```

You are looking for a domain with `AuthenticationType` of `Managed`, `IsVerified` of `True` and `IsInitial` of `False`. Its name must not end in `onmicrosoft.com`.

If every custom domain is federated, there are two options. Add and verify another domain that you own and leave it managed, or use [Fix B](04-fix-the-sending-system.md). Do not convert a federated domain to managed only for this, because that changes how everyone on that domain signs in.

## Before you change it

- **SPF record.** Make sure that the SPF record of the new default domain includes Microsoft 365. The new envelope sender is on this domain, so the destination checks this domain.
- **New users.** The primary domain is the default domain for new users. Microsoft states that changing it does not change the user name of any existing user.
- **The role.** Domain Name Administrator is the least privileged role for managing domains in Microsoft Entra ID.

## Change it

In the Microsoft Entra admin center:

1. Go to **Entra ID**, then **Domain names**, then **Custom domain names**.
2. Select the managed domain you chose.
3. Select **Make primary** and confirm.

The Microsoft 365 admin center has the same setting under **Settings**, then **Domains**, as **Set as default**.

Then check that Exchange Online shows the new default, because that is the domain the fallback uses:

```powershell
Get-AcceptedDomain | Format-Table DomainName, DomainType, Default -AutoSize
```

## Receive the bounces

When a forward uses the fallback address, its bounces go to an address called `bounces` on the default domain. Microsoft states that you must create a mailbox with that name if you want to receive them.

## Status in this repository

The steps on this page come from Microsoft's documentation. They were not tested here, because the tenant in the validated run kept its existing default domain and used Fix B.

## References

- [Manage custom domain names in your Microsoft Entra ID](https://learn.microsoft.com/en-us/entra/identity/users/domains-manage#set-the-primary-domain-name-for-your-microsoft-entra-organization)
- [domain resource type (Microsoft Graph)](https://learn.microsoft.com/en-us/graph/api/resources/domain)
- [Domains FAQ: how do I set or change the default domain](https://learn.microsoft.com/en-us/microsoft-365/domains/domains-faq)
- [Sender Rewriting Scheme (SRS) in Microsoft 365](https://learn.microsoft.com/en-us/exchange/reference/sender-rewriting-scheme)
