# Kanōn 0.1.2 formatting audit

The 0.1.1 code showed raw Markdown or HTML delimiters whenever a prose text view had focus. Its passive renderer styled one inline match at a time. The 0.1.2 editor projects the stored Markdown onto the same native text views while they have focus. The Markdown source screen shows and edits the stored syntax. Fenced code remains literal and has its own syntax highlighting.

The baseline column is based on inspection of the 0.1.1 source. Physical-iPhone manual verification is pending for every command. The automated checks below are in `FormattingAuditTests` and `FormattingRenderingTests`. The release workflow records their actual results.

| Aa command | Expected visual result | Original behavior in 0.1.1 | Change in 0.1.2 | Automated checks | Manual iOS status | Remaining limits |
| --- | --- | --- | --- | --- | --- | --- |
| Bold | Bold face, with no visible delimiters | Bold face with `**` visible during editing | Applies bold font traits to the editable run | Markdown, rendered text, font trait, selection and toggle, typing and menu interaction | Pending | Runs apply independently per paragraph |
| Italic | Italic face, with no visible delimiters | Italic face with `*` visible during editing | Applies italic traits to the editable run | Markdown, rendered text, font trait, selection and toggle, typing | Pending | Runs apply independently per paragraph |
| Underline | Underline beneath the selected or typed text | Underline with `<u>` and `</u>` visible during editing | Keeps HTML in the source and applies a native underline | Markdown, rendered text, underline attribute, mixed styling, typing and removal | Pending | Recognizes supported underline tags rather than arbitrary HTML |
| Strikethrough | A strike across the text | Strike with `~~` visible during editing | Applies a native strikethrough to the editable run | Markdown, rendered text, strike attribute, selection and toggle, typing | Pending | Runs apply independently per paragraph |
| Title | Largest heading on the current paragraph | Title scale with `#` visible during editing | Hides the source prefix and maps the caret to title text | Markdown, rendered text, title font and toggle | Pending | Applies to the current or selected paragraphs |
| Heading | Second-level heading | Heading scale with `##` visible during editing | Maps the prefix to a native heading style | Markdown, rendered text, heading font and toggle | Pending | Applies to the current or selected paragraphs |
| Subheading | Third-level heading | Subheading scale with `###` visible during editing | Maps the prefix to a native subheading style | Markdown, rendered text, subheading font and toggle | Pending | Applies to the current or selected paragraphs |
| Blockquote | Quote rule and indented text | Editable `>` instead of the visual quote marker | Projects the source prefix as a quote rule with hanging indent | Markdown, quote marker, indentation and toggle | Pending | The existing command formats one quote level |
| Bulleted list | Bullet with hanging indent | Editable hyphen instead of a bullet | Maps the prefix to a visual bullet without duplicating prefixes | Markdown, bullet, indentation and toggle | Pending | Existing command creates a single list level |
| Numbered list | Numbers and hanging indent | Inserted numbers, but toggling depended on the exact original ordinal | Matches the paragraph’s list type when toggling and numbers selected paragraphs | Markdown, visible number, indentation, multiline selection and removal | Pending | The command numbers its selection. It does not renumber unrelated items. |
| Checklist | Visible checkbox with hanging indent | Editable `- [ ]` instead of a checkbox | Projects open and checked tasks as checkbox glyphs | Markdown, checkbox, indentation and toggle | Pending | The glyph represents the source task state |
| Divider | A visible horizontal rule on its own line | Editable `---` appeared as text while focused and was inserted repeatedly | Projects a rule and allows removal from the existing divider line | Markdown, visible rule, insertion and removal | Pending | A divider is a paragraph element |
| Inline code | Monospaced, shaded, literal span | Code font with visible backticks during editing | Hides fences, keeps the body literal, and sizes delimiters for embedded backticks | Markdown, visible text, monospaced font, background, nesting, typing and removal | Pending | Selections crossing paragraphs create separate inline spans |

Links, clear formatting, and a color picker are outside the existing Aa menu. The visual parser preserves unsupported syntax as source text. Cross-block selection remains separate because prose and each fenced block use separate text views.

## Interaction coverage

- Model checks cover selection mapping with emoji, partial and multiline formatting, mixed styles, applying and removing formatting, styled typing and plain continuation, deletion, rich and Markdown paste projection, raw source round trips, exact export bytes, migration, backup validation, restoration, and stable code block IDs.
- Simulator checks exercise the native Aa menu, code insertion and removal, undo and redo, code copying and language selection, note and folder workflows, raw source access, compact drawers, contextual menus, appearance, and relaunch. UIKit rendering tests inspect fonts, underline and strike attributes, indentation, marker text, and code isolation.
- Live dictation, the device share sheet and Files picker end to end, and manual testing on a physical iPhone remain unverified. Unrecognized rich-text properties are not mapped to Markdown.
