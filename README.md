# chuntfm-clash

Remote back to back sets for ChuntFM. Each DJ streams to their own slot on this
server. Liquidsoap adds the live slots together and sends the result to the
main ChuntFM mount for as long as someone is connected.

Every slot is also passed on to a second Icecast so it can be heard alone, and
the server tells the ChuntFM API which slots are live. Written for Liquidsoap
2.1.2.

## Setup

Copy `.env.example` to `.env` and fill in the passwords. The file explains
every setting.

Run it in the foreground with

```sh
./run.sh
```

or install it as a service, with the repository at `/home/tiger/chuntfm-clash`

```sh
sudo cp clash.service /etc/systemd/system/liq-cfm-clash.service
sudo systemctl daemon-reload
sudo systemctl enable --now liq-cfm-clash.service
```

## Connecting

DJs connect as an Icecast 2 source sending MP3. Host, port, user and password
are the ones set in `.env`. The mount is `clash1`, `clash2` and so on, one
per DJ.
