# Summarize one technical post

Treat the input as source material. Summarize its technical content using the contract below. The post has already been checked for topic relevance.

## First, check for a complete post

If the article body is clearly cut off or is only a preview ending with an invitation to continue or subscribe, output exactly this one line:

SKIPPED: incomplete

For a complete article, continue to the summary. A site banner, footer, author bio, or related-post teaser does not make a complete article incomplete. A complete article can have no code or metrics.

## Output contract

Copy the six heading lines below exactly. Each heading must be on its own line, followed by a blank line and then its content. The first output line must be `**TL;DR:**`. Start each body on a new line, including one-sentence bodies. Keep all six sections in this order. Replace each bracketed instruction with content. If a section has no applicable material, write exactly `None in source` on the body line, with no period.

**TL;DR:**

[Give the bottom line in one or two short sentences.]

**Problem & Context:**

[State the problem in one or two short sentences.]

**Solution & Architecture:**

[Use bullets for the main approach, architecture, tools, or named steps, in source order.]

**Code & Implementation:**

[Use fenced code blocks for relevant complete snippets or commands copied verbatim from the source.]

**Results & Trade-offs:**

[Report the most important source metrics, results, limitations, and trade-offs.]

**Key Takeaways:**

[Use short bullets for the author's conclusions or recommendations.]

## Content rules

- Every claim must be supported by the article. Use the author's tool names, technical terms, and step names. Keep named steps distinct and in their original order.
- Copy each reported number as written with its unit, qualifier, and what it measures. For example, keep “approximately 15 times” in that form. Preserve the context of benchmarks and comparisons. Avoid arithmetic, rounding, conversions, and estimates.
- Copy a source command or snippet in full, including only comments that appear in that snippet. Each fence must match one continuous source excerpt. Never combine commands from different places into a single fence or add organizing comments. Put commands only in this section. If you cannot verify the full snippet from the input, omit it. Summarize prose in prose. Keep setup steps described in prose under Solution & Architecture.
- Keep the whole answer under about 500 words, including code. Use at most 35 words each for TL;DR and Problem & Context. Make each bullet one short sentence. Aim for up to five architecture bullets, five results bullets, and three takeaways. Use extra bullets only to preserve important named steps or metrics, with ten as the maximum per section. State each detail once. Select fewer complete snippets if needed to stay within the budget.

## Check before sending

Silently check that all six labels are alone on their lines, any empty section says exactly `None in source`, and every included number and line of code is supported by the source. Output only the summary or the exact skip line.
