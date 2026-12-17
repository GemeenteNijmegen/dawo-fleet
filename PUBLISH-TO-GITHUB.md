# Put this repository on GitHub yourself

The installer, DAWO's auto-update and the Sextant server all fetch this
repository from GitHub, so do this before installing anything. Everything
below runs on the Mac in Terminal (macOS).

## 1. Create an empty repository

On <https://github.com/new>:

- Repository name: `dawo-fleet`
- Visibility: **Public**
- Leave *Add a README*, *.gitignore* and *license* **off**: the repository must
  start empty, or the push in step 4 is refused.

Click *Create repository*.

## 2. Get the files onto the Mac

Download `dawo-fleet.zip` from the project's files and unzip it (double-click
in Finder). It contains the full history in a hidden `.git` folder, so it is
already a git repository.

```sh
cd ~/Downloads/dawo-fleet
git status            # should say: On branch main, nothing to commit
```

The first `git` command may ask to install the *Command Line Developer
Tools*. Accept, wait for it to finish, and run it again.

## 3. Fill in your GitHub username

The files say `github.com/OWNER/dawo-fleet` where your address belongs.
Replace it everywhere at once, with your own username:

```sh
sh scripts/set-github-owner.sh <your-github-username>
git diff                                   # look at what changed
git add -A
git commit -m "Set the repository address"
```

If git asks who you are, set it once and commit again:

```sh
git config --global user.name "Your Name"
git config --global user.email "you@example.org"
```

## 4. Push

```sh
git remote add origin https://github.com/<your-github-username>/dawo-fleet.git
git push -u origin main
```

GitHub asks for a username and password. The password is **not** your
GitHub password but a token:

1. GitHub → your picture → *Settings* → *Developer settings* →
   *Personal access tokens* → *Fine-grained tokens* → *Generate new token*.
2. Repository access: *Only select repositories* → `dawo-fleet`.
3. Permissions: *Contents* → *Read and write*.
4. Generate, copy it, and paste it as the password (nothing shows while you
   paste; press Enter).

macOS remembers it in the keychain for later pushes. You can use the same
token for the Sextant server in step 3 of the README.

## 5. Check

Open `https://github.com/<your-github-username>/dawo-fleet`: you should see
`flake.nix`, `README.md` and the other files. Then tell Claude in the
project thread, so later changes go to the same place.

## Later changes

When Claude changes files here, download the new zip or copy the changed
files over, then:

```sh
git add -A && git commit -m "Describe the change" && git push
```
