// An invented talk to try Margin's edit mode on. Mark a page with the Pencil, send it, and see this file change.
#set page(paper: "presentation-16-9", margin: 2cm)
#set text(size: 24pt)
#show heading: set block(below: 1em)

= Do cats prefer cardboard boxes?

A small study of 40 invented cats

#pagebreak()

= What we did

- Every cat got a box and a cushion of the same size.
- We counted the minutes spent in each during one hour.
- The cushion was blue.

#pagebreak()

= What we found

#table(
  columns: 3,
  inset: 12pt,
  [], [*Box*], [*Cushion*],
  [Minutes per hour], [31], [12],
  [Cats that chose it first], [29], [11],
)

The gap is $31 - 12 = 19$ minutes.
