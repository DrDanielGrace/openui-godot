# OpenUI Coverage — openui-godot

Pure GDScript 4 implementation status. Every entry below is a **real native
Godot 4 Control** (or full builtin implementation) — zero stubs, zero external
dependencies.

## Components — 95 native Godot 4 controls

| Group | Components |
| --- | --- |
| Layout & Containers | `Col` `Row` `Box` `Grid` `Stack` `Card` `CardHeader` `Carousel` `CarouselItem` `Popover` `Spacer` `Separator` `SectionBlock` `ListBlock` `FollowUpBlock` `FollowUpItem` `Steps` `StepsItem` `TagBlock` `Tag` `Tabs` `TabItem` `Accordion` `AccordionItem` `Divider` |
| Typography & Media | `Title` `Text` `TextContent` `Caption` `Label` `Link` `Quote` `Code` `CodeBlock` `Math` `MarkDownRenderer` `Markdown` `TextCallout` `Callout` `Image` `ImageBlock` `ImageGallery` `Icon` `Flashcard` `Celebration` `Badge` `Stat` `Metric` |
| Interactive Controls | `Button` `Buttons` `IconButton` `Pressable` `Checkbox` `CheckBoxGroup` `CheckBoxItem` `RadioGroup` `RadioItem` `SwitchGroup` `SwitchItem` `Toggle` `Slider` `Select` `SelectItem` `Input` `TextArea` `Form` `FormControl` `DatePicker` `Timer` `CopyToClipboard` `OpenUrl` `ActionExpression` |
| Data & Tables | `Table` `List` `ListItem` `TodoList` `Progress` |
| Charts | `Chart` `BarChart` `HorizontalBarChart` `LineChart` `AreaChart` `PieChart` `RadarChart` `ScatterChart` |
| Native Vector SVG | `Svg` `G` `Rect` `Circle` `Ellipse` `Line` `Path` `Polygon` `Polyline` `SvgText` |

## Built-in functions — 73 implemented in pure GDScript

| Group | Functions |
| --- | --- |
| Collections | `Count` `First` `Last` `Sum` `Avg` `Min` `Max` `Filter` `Sort` `Each` `Append` `Prepend` `Concat` `Remove` `RemoveAt` `Update` `Toggle` `Includes` `Find` `IndexOf` `Take` `Slice` `Unique` `Reverse` `Range` `Pick` `Shuffle` `Flatten` `Chunk` |
| Math / finance / units | `Round` `Abs` `Floor` `Ceil` `Pow` `Sqrt` `Random` `Clamp` `Percent` `Lerp` `Allocate` `Payment` `Convert` |
| Strings / formatting | `Format` `Join` `Plural` `Pad` `Upper` `Lower` `Trim` `Capitalize` `Split` `Replace` `Duration` `Default` `MixColor` |
| Dates / time | `Now` `Today` `FormatDate` `AddDays` `AddMonths` `DaysBetween` `MonthsBetween` `StartOf` |
| Analytics | `GroupBy` `Pivot` `Top` `Between` `Bucket` `Cumulative` `MovingAvg` `Change` `Histogram` `Stats` |

Total in `BUILTIN_FUNCTIONS`: **73**. Every one is exercised by concrete assertions in
`tests/run_functions.gd` (101/101 passing).

## Verification matrix

| Suite | Result |
| --- | --- |
| Level 1 conformance (official fixtures) | 64/64 |
| Level 2 interactions (official fixtures) | 12/12 |
| Builtin functions | 101/101 |
| Streaming skeleton placeholders | 7/7 |
| UI smoke (components + themes + URL security) | 30/30 |
| [Streaming comparison](STREAM_EQUALITY.md) vs `@openuidev/lang-core` 1.3.0 | 24/24 completed samples and 1,405/1,430 pushes matched on the checked fields |

URL security: `Link`/`@OpenUrl`/`Image` allow `https://` only;
`javascript:`, `file:`, `data:` schemes are blocked and verified by tests.
