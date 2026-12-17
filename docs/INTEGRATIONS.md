# Integrations (GoFuel Connect)

Status: no external integration is connected. The application never presents an unconnected integration as working.

| Integration | Phase | Depends on |
| --- | --- | --- |
| Lovable AI Gateway (language and multimodal models) | 5 | Nothing external |
| Invitation and notification email | 2–3 | A sender domain owned by GoFuel |
| Bank statement CSV and Excel import | 8 | Sample statements from the banks used |
| Mobile money (M-Pesa, Mixx by Yas, Airtel Money, HaloPesa) | 8 | Commercial agreements and provider credentials |
| WhatsApp Business | 8 | Approved business account and message templates |
| SMS | 8 | Provider account |
| Fiscal devices / EFPP / TRA | 8 | Authorized provider access; no connectivity is claimed until tested |
| Forecourt controllers, dispensers, tank gauges | 8 | Vendor-approved, read-only adapters and engineering review |
| Subscription payments | 9 | Payment provider |
| Go Trans, CCTV, accounting software | Later | To be scoped |

Every connection will record provider, status, credentials reference, last sync, history, errors, retry controls, data mapping, webhook verification and idempotency policy. Stations can run manual, semi-automated or fully automated; hardware is never required.
