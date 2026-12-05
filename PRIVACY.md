# Privacy policy

Last updated: December 5, 2026

RoleSave is software you run yourself. Its developers do not run a RoleSave
service, and never receive your data. RoleSave has no analytics, no tracking,
and no advertising.

## The extension

The RoleSave Chrome extension talks only to the RoleSave server you connect it
to, at the address you type in. It reaches no other site.

**What it reads.** When you open the extension, it reads the page in your
current tab to find the job's title, company, position, and address. When you
click **Save job description**, it saves a copy of that page. It reads nothing
from other tabs, does nothing on pages you don't open it on, and never reads
your browsing history.

**What it sends.** Your email and password when you sign in, and the saved page
with its company, position, and address when you save a job. All of it goes to
your RoleSave server, and nowhere else.

**What it keeps in your browser.** Your server's address and public settings,
your sign-in session, and the applications you are in the middle of. In-progress
applications and failed saves are removed after seven days. Signing out ends
the session. **Change** next to the server name forgets the server and gives
back the access Chrome granted to it.

The extension asks Chrome for these permissions:

| Permission | Why |
| --- | --- |
| `activeTab` | To read the job posting in the tab you are on, only when you open the extension. |
| `scripting` | To find the company and position on that page. |
| `pageCapture` | To save a copy of that page, so the posting is kept even if it is taken down. |
| `storage` | To remember your server, your session, and your applications in progress. |
| Access to your server's address | To reach the one RoleSave server you connect, after you approve it. |

## The server

Your RoleSave server keeps your account (your email and a hashed password), the
roles you track, their timelines and actions, PDFs of saved job pages, and files
you upload. They stay on the computer or server it runs on.

A saved page is converted into a PDF on that server, with no network access,
and the copy of the page is then deleted. If a save fails, its copy is deleted
after seven days, and the record of the failure after 90 days.

The server sends email only if whoever runs it has set up an email service, and
only to confirm an address or reset a password. That email passes through the
service they chose.

If someone else runs the RoleSave server you use, they hold your data, and you
should ask them how they handle it.

## Use of your data

RoleSave uses your data only to provide its features to you. It does not sell
it, use it for advertising, or pass it to anyone other than the server you
choose. The extension's use of information follows the
[Chrome Web Store User Data Policy](https://developer.chrome.com/docs/webstore/program-policies/user-data-faq),
including its Limited Use requirements.

## Questions

Open an [issue](https://github.com/JainShreya26/RoleSave/issues), or for a
security problem, follow [SECURITY.md](SECURITY.md). Changes to this policy are
recorded in this repository's history.
