# Patient safety

Some of the APIs that people manage with this plugin are used in clinical systems. If a key stops working, so does whatever depends on it, such as the growth charts in a hospital's records.

**Status: draft.** Nobody responsible for clinical safety has agreed this page yet. It isn't a safety case, and doesn't meet DCB0129 or DCB0160 by itself. If you use the plugin with clinical systems, have your own clinical safety officer look at it.

## What it does, and doesn't

It gives people keys, shows how they're used, and lets a team suspend, replace or move them. It's for the people who run an API and the technical staff who use it, not for clinicians treating patients.

It isn't in the path of calls to your APIs, so they carry on if your forum is down. It doesn't read what's in them, or calculate or advise on anything clinical. People can send a request from the API reference and see the answer, but that's for trying out an endpoint, not for making decisions about a patient.

## Hazards

These haven't been scored for how likely or severe they are.

| Code | What could happen | What makes it less likely |
| --- | --- | --- |
| H1 | Your team suspends or replaces a key that a live system is using, and its calls stop | Only admins and managers can. They have to give a reason, and whoever has the key is told. They can [ask for it to be replaced by a date](docs/how-it-works.md#suspending-or-replacing-a-customers-key) instead, and nothing is turned off when that passes. A suspended key can be turned back on. [Lots can only be replaced at once](docs/how-it-works.md#keys-nobodys-used-for-a-year) if they've had no calls for a year, which is checked again just before each one. |
| H2 | Someone turns off their old key before every system has the new one | [Both work until they say they've finished](docs/how-it-works.md#replacing-a-key), and they're asked to check first. Azure can't say which of the two a call used. |
| H3 | A key that looked unused is turned off, but was needed, such as by a backup system | Only keys with no calls for 90 days can be [asked about](docs/how-it-works.md#keys-nobodys-using). None goes off without an answer unless your team decides to, and customers can turn theirs back on. |
| H4 | A key reaches a limit during a clinic, and calls are blocked | Only [limits set in Azure](docs/how-it-works.md#limits) block calls, never guide limits set here. People can be alerted at 75% and 90%. |
| H5 | Moving a key to another plan takes away an API or lowers its limit | Customers can only ask for plans with every API their key can use now. That's checked again when somebody approves it. |
| H6 | Someone relies on an alert that doesn't come, or on figures that are out of date | Pages say how recent their figures are. Alerts are off until you turn them on, and [don't cover everything](docs/how-it-works.md#alerts), so clinical systems need their own monitoring. |
| H7 | A real patient's details are sent from the API reference | Sending is off until an admin allows it for an endpoint. What's sent and what comes back [aren't stored or logged](docs/how-it-works.md#whats-stored-and-what-isnt). |
| H8 | A customer's systems use the spare key, and it's changed when they start replacing theirs | It's only changed if your team [asked for that](docs/how-it-works.md#if-somebody-could-have-seen-the-spares). They're shown the end of the key we think they use, and have to say it's the right one first. |

If you find another, [open an issue](https://github.com/rcpch/discourse-apim/issues). If it's also a security problem, [report it privately](SECURITY.md).

## Do medical device rules apply?

Nobody has decided yet. This is what whoever does will need to fill in:

- **Intended purpose:** managing access to APIs, as above. It makes no clinical claims.
- **Decided by, and their role:**
- **Date decided:**
- **Next review:**
- **Evidence:** the MHRA's [guidance on borderline products](https://www.gov.uk/guidance/borderline-products-how-to-tell-if-your-product-is-a-medical-device)
- **Conclusion:**
- **What to do next, and who by:**
- **Look again if:** the plugin starts to read, change or interpret clinical data, or is used by clinicians or patients.

The APIs behind it need their own assessments.
