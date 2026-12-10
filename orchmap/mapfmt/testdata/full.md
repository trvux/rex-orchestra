# auth-run
--- slice 1: MVP
## foundation
- [x] users table + migration #users @A · done when: migration runs, users table exists
## Sign up
- [x] sign-up form @A · done when: submit creates a user
- [x] API /register @A · done when: returns 201, duplicate email returns 409
## Log in
- [x] login form @B · done when: shows a wrong-password error
- [x] API /login @B <users · done when: correct password returns 200
- [!] sign JWT #jwt @B <users · done when: login returns a valid token
  ! B chose JWT over sessions: no state to store on the server
## Use app
- [x] guard middleware @C · done when: private route returns 401 without a token
- [x] test middleware @C · done when: 6 cases pass
## Log out
- [ ] delete token @B · done when: API calls after logout get 401
--- slice 2
## Sign up
- [ ] email verification · done when: emailed link activates the account
## Log in
- [!] refresh token · done when: expired token renews itself
  ! planned but moved to slice 2, needs your OK
## Use app
- [ ] admin permissions · done when: regular user gets 403 on /admin

## @workers
- A done: foundation + sign-up finished
- B blocked: waiting for approval of Bash npm test
- C done: 6/6 tests pass

## @mechanism
┌────────────┐  POST /login   ┌────────────┐  query   ┌─────────┐
│ Login form │ ─────────────▶ │ API /login │ ───────▶ │  users  │
└────────────┘                └─────┬──────┘          └─────────┘
                                    │ sign JWT
                                    ▼
all other routes ◀──────── ┌────────────────┐
                           │ Middleware JWT │
                           └────────────────┘
