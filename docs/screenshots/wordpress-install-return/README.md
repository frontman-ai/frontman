# WordPress onboarding recordings

[Compare the WordPress-first and existing-customer flows side by side](two-flows.html).

The WordPress-first video shows the older Settings step. In the current flow, administrator sign-in links an enabled site, and **Connect your agent** opens the guide for supported agents.

| Where the user starts | Recording | What to look for |
|---|---|---|
| WordPress, with no Frontman account | [Install and open the editor (51 s)](after-changes-wordpress-first.mp4) | At 0:11, activation leaves the admin on the Plugins screen. **Open Frontman** starts editor sign-in in a popup. At 0:45, **Connect your agent** has opened Settings, but **Connect this site** is still unclicked. No site connection was saved. |
| An assistant, with a saved WordPress site and an active plan | [Review assistant access (18 s)](after-changes-existing-customer.mp4) | Frontman goes straight to **Your site is ready**. **Access details** explains that permission covers all connected sites in the account. There is no WordPress visit or checkout. The recording stops before **Continue to your assistant** is submitted. |
| An assistant, with no Frontman account or WordPress plugin | [Install, approve, and reach checkout in one tab (33 s)](single-tab-setup.mp4) | At 0:05, the user chooses a plan and enters the site. After activation, **Continue assistant setup** resumes the request in the same tab. At 0:24, explicit site approval saves the connection and opens test checkout. Activation alone does neither. |

These local recordings predate removal of the rollout switch shown in the captions. Eligible assistant-first setups now use the same tab without configuration. WordPress installed the unpublished plugin through its native ZIP uploader, not from the public directory. The WordPress-first run verified that all 335 installed files matched the candidate archive (SHA-256 `b4b0a0a349f66191a141c7b2f8bc057f0701c513c879fbdca278a8fea101b17e`).

**Still to verify in ChatGPT:** Email and checkout used local test services. None of the recordings establishes that ChatGPT opens, preserves, or returns to the same authorization window. To verify that, start the connection from a private ChatGPT workspace pointed at an HTTPS staging deployment. Use a disposable WordPress site with the matching plugin and test billing. Confirm that approval leads to checkout in the same window and that final authorization returns to the initiating workspace. Then request a read-only site listing.
