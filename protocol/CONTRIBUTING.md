# Contributing

Thanks for taking an interest in island.

- **A change to the protocol** changes SPEC.md, and the `.proto` or the
  vectors with it, in one pull request. Say what an implementation has to do
  differently, and whether peers on the old and the new version still talk.
- **The wire format only grows.** Field numbers are never reused or
  renumbered, and a removed field is reserved. `buf lint` and `buf format`
  run on every pull request.
- **Vectors come from two implementations.** A new or changed vector is
  computed by an implementation of the protocol and checked by a second,
  independent one (another language or library), and the pull request says
  which.
- **Threat model.** The edge is hostile. Read "Against the edge" in SPEC.md
  before proposing anything it carries or stores.

By contributing you agree that your work is released under the
[MIT License](LICENSE).
