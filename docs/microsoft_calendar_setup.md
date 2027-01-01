# Setting up Microsoft (Outlook) calendar sign-in

What this gets you: the "Connect Outlook / Microsoft 365" button on the add-calendar page. The button only appears when both `MICROSOFT_CLIENT_ID` and `MICROSOFT_CLIENT_SECRET` are set (`config/initializers/calendar_sign_in.rb`).

These steps come from Microsoft's documented process, not from a run-through against your account, so some portal labels may differ slightly.

## Values the app expects

| Thing | Value |
| --- | --- |
| Production redirect URI | `https://thehomemakershaven.com/users/auth/microsoft_calendar/callback` |
| Local redirect URI | `http://localhost:3000/users/auth/microsoft_calendar/callback` |
| Account types | Any organisation **and** personal Microsoft accounts (the app uses the `/common` endpoint) |
| Permissions (delegated) | `offline_access`, `User.Read`, `Calendars.Read` |
| Env vars | `MICROSOFT_CLIENT_ID`, `MICROSOFT_CLIENT_SECRET` |

The production host is taken from the `APP_HOST` default in `config/environments/production.rb`. If the live site is served from `www.` or another host, use that instead. The redirect URI must match exactly, including scheme and no trailing slash.

## 1. Sign in to the Entra admin center

- [ ] Open [App registrations](https://entra.microsoft.com/#view/Microsoft_AAD_RegisteredApps/ApplicationsListBlade) (the same page in the Azure portal is [here](https://portal.azure.com/#view/Microsoft_AAD_RegisteredApps/ApplicationsListBlade)).

If the page says you have no directory, you need one first. A [free Azure account](https://azure.microsoft.com/free) creates one; app registrations themselves cost nothing.

## 2. Register the app

- [ ] Click **New registration** ([direct link](https://portal.azure.com/#view/Microsoft_AAD_RegisteredApps/CreateApplicationBlade/quickStartType~/null/isMSAApp~/false)).
- [ ] **Name:** `HomemakersHaven`. Users see this on the consent screen.
- [ ] **Supported account types:** "Accounts in any organizational directory and personal Microsoft accounts". Any other choice breaks sign-in, because the app talks to the `/common` endpoint.
- [ ] **Redirect URI:** platform **Web**, value `https://thehomemakershaven.com/users/auth/microsoft_calendar/callback`.
- [ ] Click **Register**.
- [ ] On the Overview page, copy **Application (client) ID**. This is `MICROSOFT_CLIENT_ID`.

## 3. Add the local redirect URI

- [ ] Go to **Authentication** in the app's left menu.
- [ ] Under the **Web** platform, click **Add URI** and enter `http://localhost:3000/users/auth/microsoft_calendar/callback`.
- [ ] Leave the "Implicit grant and hybrid flows" boxes unticked.
- [ ] Click **Save**.

## 4. Create the client secret

- [ ] Go to **Certificates & secrets** → **Client secrets** → **New client secret**.
- [ ] Description: `production`. Expiry: 24 months (the longest offered).
- [ ] Copy the **Value** column straight away with its copy button. It is shown only once. Do not copy **Secret ID**, which is a different thing.
- [ ] This is `MICROSOFT_CLIENT_SECRET`.
- [ ] Put a calendar reminder a few weeks before the expiry date. When the secret expires, every Outlook calendar stops syncing and shows the "usually temporary" error, not the "sign in again" one, so it is easy to misread.

## 5. Add the API permissions

- [ ] Go to **API permissions** → **Add a permission** → **Microsoft Graph** → **Delegated permissions**.
- [ ] Tick `offline_access`, `User.Read` (usually already there) and `Calendars.Read`.
- [ ] Click **Add permissions**.

You do not need "Grant admin consent". That button only covers your own directory; each user consents for themselves when they sign in.

## 6. Fill in branding

- [ ] Go to **Branding & properties**.
- [ ] Add the logo, home page URL, terms of service URL and privacy statement URL (`https://thehomemakershaven.com/privacy`, or wherever the privacy page lives).
- [ ] Set **Publisher domain** to your domain. The portal walks you through proving ownership by hosting a small JSON file or adding a DNS record.

## 7. Set the keys

**Locally**

- [ ] Add both lines to `.env`:
  ```
  MICROSOFT_CLIENT_ID=<application client id>
  MICROSOFT_CLIENT_SECRET=<secret value>
  ```
- [ ] Restart the Rails server and Sidekiq. The keys are read at boot.

**Production (Railway)**

- [ ] Open the project in the [Railway dashboard](https://railway.com/dashboard), go to the web service's **Variables** tab, and add both variables.
- [ ] Add the same two variables to the Sidekiq worker service. The worker is what refreshes tokens during sync.
- [ ] Paste from the portal's copy button, not from terminal output, so no stray characters come along.
- [ ] Redeploy both services.

## 8. Test it

- [ ] Go to Calendars → Add calendar. The "Connect Outlook / Microsoft 365" button should now show.
- [ ] Connect a personal Outlook.com account. You should land back on the calendar with "… connected", and events should appear within a moment.
- [ ] Open the calendar's settings and use **Sign in again**. It should reconnect the same calendar, not add a second one.
- [ ] Start a connect and press Cancel on Microsoft's page. You should return to the add page with the "wasn't connected" message.
- [ ] Repeat the connect from the iOS or Android app.
- [ ] If you have one, try a work or school account (see the next section for what may happen).

To test the "permission is gone" path, remove the app's access at [account.live.com/consent/Manage](https://account.live.com/consent/Manage) (personal accounts) or [myapps.microsoft.com](https://myapps.microsoft.com) (work accounts), then run a sync.

## 9. Publisher verification (needed for most work and school accounts)

Personal Outlook.com, Hotmail and Live accounts work as soon as the steps above are done.

Work and school accounts are different. Microsoft does not let users in other organisations consent to an app from an unverified publisher for anything beyond basic sign-in, and `Calendars.Read` counts. Those users see "Need admin approval" unless their own IT admin approves the app. Verification removes that block for organisations that allow user consent, and puts a blue "verified" badge on the consent screen.

- [ ] Join the Microsoft AI Cloud Partner Program (free) from its [enrolment page](https://partner.microsoft.com/dashboard/account/v3/enrollment/introduction/partnership) and complete its business verification. Sign in with a work account from the directory that holds the app registration, not a personal Outlook.com account. The plain [Partner Center dashboard](https://partner.microsoft.com/dashboard) shows an empty "No quick starts are available" page until you are enrolled.
- [ ] Once enrolled, find your Partner ID (called PartnerID or MPN ID) in Partner Center under the gear icon → **Account settings** → **Identifiers**, in the row of type "PartnerGlobal".
- [ ] Make sure the app's publisher domain (step 6) matches the domain verified in Partner Center.
- [ ] In the app registration, go to **Branding & properties** → **Publisher verification** → **Add verified publisher** and enter your Partner ID.

Details and troubleshooting: [Publisher verification overview](https://learn.microsoft.com/en-us/entra/identity-platform/publisher-verification-overview) and [Mark your app as publisher verified](https://learn.microsoft.com/en-us/entra/identity-platform/mark-app-as-publisher-verified).

Some organisations block all third-party apps regardless. Those users can still add their calendar with an ICS link.

## Troubleshooting

| What you see | Likely cause |
| --- | --- |
| No Outlook button on the add page | One of the two env vars is missing, or the server was not restarted |
| `AADSTS50011` redirect URI mismatch | The URI in step 2 or 3 differs from the site's real host, scheme or path |
| `AADSTS700016` application not found, or `unauthorized_client` | Wrong client ID, or the account type in step 2 is not "any organisation and personal" |
| `AADSTS7000215` invalid client secret | The Secret ID was copied instead of the Value, or the secret has expired |
| "Need admin approval" | Work account in an organisation that needs publisher verification or admin consent (step 9) |
| Connected, but syncs fail with the "usually temporary" message | Worker service is missing the env vars, or the secret expired |

## Reference

- [Register an application](https://learn.microsoft.com/en-us/entra/identity-platform/quickstart-register-app)
- [Calendar view API](https://learn.microsoft.com/en-us/graph/api/calendar-list-calendarview) (what `CalendarAccount::Microsoft` calls)
- [Refresh token lifetimes](https://learn.microsoft.com/en-us/entra/identity-platform/refresh-tokens)
- Code: `lib/omniauth/strategies/microsoft_calendar.rb`, `config/initializers/devise.rb`, `app/models/calendar_account/microsoft.rb`
