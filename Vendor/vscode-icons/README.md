# vscode-icons artwork

Source: https://github.com/vscode-icons/vscode-icons/tree/177a138e8e563df87d6dbd557a6c0316f68741cb

Copyright: The vscode-icons Contributors and respective brand owners.

Upstream states that icons are licensed under Creative Commons Attribution-ShareAlike (CC BY-SA); branded icons retain their respective copyright licenses. See the upstream README License section and https://creativecommons.org/licenses/by-sa/4.0/ . The upstream software license is preserved in LICENSE. No ownership of brand artwork is claimed.

All file SVGs and the source mapping tables from this revision are preserved here. ICNS files in NeoNoto/Resources/FileIcons are transparent raster conversions without artwork changes, shared under the same applicable artwork terms. Folder icons are outside the file sidebar's scope.

FileIconMappings.json follows enabled upstream file associations scoped to the file extensions and special filenames supported by NeoNoto's syntax coloring (`EditorLanguage.detect(url:)`), and uses the explicit React artwork for JSX/TSX. Exact filenames take precedence over simple extensions. Common standalone HTML, YAML, Sass, Less and HCL associations take precedence over framework-specific language associations. Light artwork is selected for a light sidebar. Plain text, unknown files, and Untitled drafts keep NeoNoto's existing document symbol.

Finder uses extension associations, including compound extensions where supported by Launch Services; filename-only associations are available in the sidebar. Installing NeoNoto does not change the user's default handlers. The existing generic document type remains the fallback. Icon-only declarations use the None role so they do not add hundreds of writable formats to native Save panels.

To regenerate ICNS on macOS, use resvg-py 0.5.0 to render the SVG at 16, 32, 64, 128, 256, 512, and 1024 pixels. Encode PNG payloads in the standard ICNS elements icp4/icp5/icp6/ic07/ic08/ic09/ic10 and Retina elements ic11/ic12/ic13/ic14. No runtime dependency is required.

Built-in language filename/extension associations supplement the upstream tables using microsoft/vscode revision b761d86e2cfb74b72d397567fe525000887c1e76. Source data is preserved in vscode-builtin-languages.json under the MIT license in VSCode-LICENSE.txt. Existing explicit upstream file matches take precedence.

Sidebar contrast adaptation: single-color artwork below mid luminance without an upstream light/dark pair uses its original alpha mask with a 45% white blend in dark mode. The original ICNS and Finder artwork remain unchanged. darkTints stores the resulting RGB values.
