// The "Vote on what's next" polls. Pack owners vote on which pack or fix
// comes first (see worker/src/votes.js and site/vote.html).
//
// To start a new poll, add one here with a new id and redeploy the Worker.
// Leave old polls in the list with an end date in the past: their results
// stay readable, and votes for them are refused.
//
//   id        short, never reused (votes are stored under it)
//   question  shown above the options
//   options   [{ id, text, note? }]; ids are stored with each vote, so don't
//             rename an id once voting has started (the text can change)
//   opens     ISO date-time the poll starts taking votes
//   closes    ISO date-time it stops (results stay visible)

export const POLLS = [
  {
    id: "2026-12-next",
    question: "What should come first in 2.0?",
    options: [
      { id: "speed", text: "Speed route", note: "The fastest way to 60: fewer small quests, more dungeons, tighter flights and hearths." },
      { id: "hardcore", text: "Hardcore-safe route", note: "Stays away from risky elites and deadly quests, with a warning before every danger spot." },
      { id: "dungeons", text: "Dungeon walkthroughs", note: "Inside each dungeon: the boss order, where your quest objectives are, and what to watch out for." },
      { id: "classes", text: "Class packs", note: "When to train, which abilities matter, a leveling talent build and every class quest." },
      { id: "level60", text: "Level 60 pack", note: "Attunements for Onyxia, Molten Core and Blackwing Lair, pre-raid gear and reputation routes." },
      { id: "fixes", text: "Polish the 12–60 campaign", note: "Fix the steps you've reported before starting anything new." },
    ],
    opens: "2026-12-01T00:00:00Z",
    closes: "2027-01-16T00:00:00Z",
  },
];

// Is the poll taking votes at this moment?
export function pollOpen(poll, now = new Date()) {
  const t = now.getTime();
  return t >= Date.parse(poll.opens) && t < Date.parse(poll.closes);
}
