# NEXT smiley assets

The 298 GIF/PNG files are copied byte-for-byte from the website workspace's
`[Frontend]euframe-community/public/smilies`, using its
`app/config/smilies-manifest.ts` as the rendering whitelist and picker catalog.

`classic` corresponds to 经典 (92 files); `pony` corresponds to 小马 (206 files).
The total source size is 2,892,138 bytes. No image conversion or network fetch is
performed. Asset paths are separate from the website's message shortcodes.

Regenerate from the repository root with:

```powershell
node tools/sync_next_smilies.cjs 'D:\EYPA.Soft\EUFrame_ 网站框架'
```

Then format `lib/data/next/next_smiley_catalog.dart` with the pinned Dart SDK and
run the shared checks. The generated catalog records the source manifest hash.
