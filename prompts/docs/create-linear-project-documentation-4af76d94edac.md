# Create Linear Project Documentation

Write documentation as a **single, unbroken train of thought**. Every section must flow logically from the previous one, moving smoothly from high-level intent ("why this exists") down to concrete execution ("how the code actually runs").

## Core Writing Rules

1. **Progressive Disclosure**: Start with zero jargon. Introduce technical terms only in the _Concepts_ section before using them in _Implementation_.
2. **Narrative Bridges**: End each section (or begin the next) with a brief transition showing _why_ the previous section leads directly into the next.
3. **Grounded in Reality**: Inspect the repository before writing. Reference real file paths, module names, commands, and environment variables—never invent placeholders when actual code exists.
4. **Clarity over Density**: Keep paragraphs short. Prefer concrete examples and simple diagrams over walls of text.

## Document Structure (`docs/OVERVIEW.md` or `README.md`)

Follow this exact five-stage progression, increasing detail at each step:

### 1. The Idea (Elevator Pitch — ~3–5 sentences)

- **Detail level**: Executive / non-technical.
- **Goal**: State what the project is, who it is for, and the core value it delivers in plain language.
- **Bridge**: End by pointing toward the friction or gap that makes this idea necessary.

### 2. The Problem (Why Existing Approaches Fall Short)

- **Detail level**: Domain-focused, still minimal implementation jargon.
- **Goal**: Define the pain points, bottlenecks, or failure modes in the current workflow. Include concrete constraints (scale, latency, cost, UX friction).
- **Bridge**: Conclude with the core requirement any viable fix must satisfy.

### 3. The Solution (High-Level Approach & Trade-offs)

- **Detail level**: Architectural overview.
- **Goal**: Explain _how_ this project solves the problem at a conceptual level.
- **Include**:
  - A simple ASCII or Mermaid data-flow diagram showing inputs -> system -> outputs.
  - Key design trade-offs (what was deliberately chosen vs. left out).
- **Bridge**: Introduce the building blocks needed to pull this off.

### 4. Core Concepts (Mental Model & Vocabulary)

- **Detail level**: System mechanics & abstractions.
- **Goal**: Define the 3–6 fundamental primitives, models, or lifecycle stages a developer must understand before reading the code.
- **Format**: For each concept, state **What it is**, **Why it exists**, and **How it interacts** with adjacent concepts.
- **Bridge**: Map these abstract concepts directly onto the repository layout.

### 5. Implementation (From Concepts to Code)

- **Detail level**: Code-level, actionable, exact.
- **Goal**: Show how the concepts are realized in this specific codebase.
- **Include**:
  - **Repository Map**: Directory tree annotated with which _Concept_ lives where.
  - **Execution Walkthrough**: Step-by-step trace of the primary flow (referencing exact files, entry points, functions, or schemas).
  - **Running & Extending**: Exact setup commands, required env vars, and where to hook in new features.

## Workflow

1. Scan the repo (`README`, package manifests, entry points, core modules) to map out the actual system.
2. Draft the document strictly following the 5 stages above.
3. Self-check: Verify that no term appears in Section 1–3 before being defined, and every file path or command in Section 5 exists in the repo.
