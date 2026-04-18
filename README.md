# merkle-shell

> **v0.1** | Status: **BETA**

```
$ msh
[e3b0c44298fc] ~/$ ls
[e3b0c44298fc] ~/$ touch test
[126c22447247] ~/$ rm test
[e3b0c44298fc] ~/$
```

A sandboxed shell where every filesystem state is content-addressed. Each time your prompt renders, `msh` hashes the working directory and stores the tree as a git ref keyed by its hash. You can return to any prior state by passing its hash.

## Try it

```sh
docker run -it --rm nixos/nix sh -c "nix --extra-experimental-features 'nix-command flakes' profile add github:eversibility/merkle-shell && mkdir test && cd test && msh"
```

## How it works

1. `msh` copies your current directory into a tmpdir and drops you into a shell session.
2. After each command completes (prompt rerenders), the working directory is hashed (SHA-256 of all file contents) and the result is stored as a git tree under `refs/states/<hash>` in a bare repo at `.msh/data/repo.git`.
3. Your prompt shows the current hash: `a1b2c3d4e5f6 ~/$`
4. Exit the shell and run `msh <hash>` to restore that exact filesystem.


## Requirements

- [Nix](https://nixos.org/download/) with flakes enabled

## Usage

```sh
# enter a new sandbox rooted in the current directory
nix run github:eversibility/merkle-shell

# restore a previous state
nix run github:eversibility/merkle-shell -- a1b2c3d4e5f6
```

## License

This project is currently released under the Commons Clause license.

This means you are free to use, modify, and explore the code,
but not to sell or offer it as part of a commercial product or service.

We may transition to a more permissive open-source license
as the project matures.
