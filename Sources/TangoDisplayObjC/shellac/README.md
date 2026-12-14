# ShellacFilters DSP cores — vendored, do not edit

Verbatim copies of the portable declick and dehum cores from
<https://github.com/shaforostoff/shellacfilters> (`plugins/MacAU/Declick/`, `plugins/MacAU/Dehum/`, and the retune core from
`plugins/foobar2000_dsp/foo_dsp_retune/`).
MIT — see `LICENSE.txt`.

Update by re-copying from upstream, never by editing in place; the ports are only comparable to each
other while they stay identical. `TDRestoration.mm` is the only file that should differ between hosts.

Fetched at tag `v.1.1.3`, commit `f7f4e49` (2026-12-07). `retune_core.{h,cpp}` from
`plugins/foobar2000_dsp/foo_dsp_retune/` at the same tag.
