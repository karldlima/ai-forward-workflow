# Design system guide

We use design systems in frontend projects to establish a single source of truth that promotes brand cohesion, reusability and developer experience.

## Characteristics

Three characteristics are internal: they apply to any design system. The other three are external: a choice, based on what matters to the project.

| Characteristic | What to choose | Applies to |
| --- | --- | --- |
| Flexibility | Unopinionated headless libraries (Radix UI) over opinionated full libraries (Ant Design) | A choice |
| Performance | Unopinionated headless libraries (Radix UI) or a utility library over CSS-in-JS | A choice |
| Accessibility | A library that offers semantic HTML, ARIA labels and support for impaired users: keyboard support, screen reader support, colour contrast support | A choice |
| Maintainability | Rigid shared HOC wrappers and governance meetings | Any design system |
| Scalability | SemVer (major, minor, patch) and a documented rollout: clone and deprecate, or a coordinated staged migration | Any design system |
| Usability | Developer experience: Storybook documentation, examples, naming conventions, intuitive component APIs | Any design system |

## Process

Implementing a design system follows three steps:

1. **Requirements:** gather the existing UI inconsistencies and pain points, the timeline, the accessibility demand, browser compatibility, viewports, multi-tenancy and the shared design first principles.
2. **Architecture layers:** see [Layers](#layers).
3. **Adoption and governance:** see [Adoption and governance](#adoption-and-governance).

## Layers

A design system is built in this order, each layer on the one before:

1. **Design foundations:** tokens, atomic design, Figma.
2. **Scripting language:** Sass with BEM, plain CSS, or CSS Modules with a normalize.css.
3. **Architecture pattern:** monorepo, monolith, micro-frontends or multiple repos.
4. **Component library:** a shared component library with base components, HOC wrappers and custom hooks. It can be an npm package, monorepo shared packages or a monolith global folder. It has three dimensions: distributed or packaged, headless or pre-styled, opinionated or unopinionated.
5. **Styling layer:** Tailwind utilities, CSS variables and CVA. Multi-tenancy is decided here.
6. **Documentation and CI:** Storybook with MDX usage examples; regression testing through Jest and Enzyme, or RTL unit tests, on the Storybook components; snapshot testing; axe accessibility testing through Playwright end-to-end tests; automated semantic versioning with release-please. All of it runs as GitHub Actions in the CI pipeline.

## Design foundations

Design tokens come in three levels:

- **Primitive tokens:** raw values, for example `--blue-500: #2563EB;`.
- **Semantic tokens:** the meaning behind a value, for example `--color-primary: var(--blue-500);` or `--color-text-primary: #111827;`.
- **Component tokens:** for example `--button-primary-background: var(--color-primary);`.

Add typography and spacing tokens, then establish the folder structure from the component tiers below.

## Component tiers

Every component belongs to one of three tiers, and the workflow creates one folder per tier inside the project's `components` folder:

| Tier | Folder | What it is | May import from |
| --- | --- | --- | --- |
| Base | `components/base` | A primitive: a single, generic building block such as a button, input or icon. No business knowledge | Nothing outside `base` |
| Shared | `components/shared` | A composite: a combination of several base components, reusable across features, such as a search field or a modal | `base` |
| Domain | `components/domain` | Specific to a product domain: a combination of base and shared components, perhaps with bespoke parts, such as a `SourceStatusFilter` | `base` and `shared` |

Dependencies point one way, from domain to shared to base. A component moves down a tier when a second feature needs it, and a base component never learns about the domain.

## Styling methodologies

| Styling methodology | Onboarding | Naming convention | Reusability and scaling | Multi-tenancy |
| --- | --- | --- | --- | --- |
| Sass (SCSS) | Moderate | Flexible; team-defined | High | High |
| BEM | Easy | Excellent: strict convention | Moderate | Moderate |
| CSS | Easy | None enforced | Low to moderate | Moderate |
| CSS Modules + CSS vars | Easy | Locally scoped naming | High | High |

Sass modules give the benefits of Sass and CSS Modules together. BEM can be used with any of these.

## Component libraries

Accessibility columns: how well the library supports accessibility, keyboard use and semantic HTML. Performance: whether the library uses runtime CSS-in-JS. Flexibility: whether it is headless or unstyled, and whether it is unopinionated.

| Component library | A11y support | Keyboard support | Semantic HTML | Runtime CSS-in-JS | Headless / unstyled | Unopinionated |
| --- | --- | --- | --- | --- | --- | --- |
| MUI | Strong | Yes | Yes | v5: yes; v6: Pigment option | Version-dependent | No: Google's design philosophy, specific ways to interact with theme providers and design tokens |
| Ant Design | Built-in | Yes | Yes | Yes (CSS-in-JS) | No | No |
| Chakra UI | Built-in | Yes | Yes | Yes | No | No |
| Shadcn/ui | Radix-based | Yes | Yes | No | Partially | Moderate: styled in a certain way |
| Radix UI | Strong | Yes | Yes | No | Yes | Yes |
| React Aria | Excellent | Yes | Yes | No | Yes | Yes |
| Mantine | Built-in | Yes | Yes | Yes | No | No: all-in-one, with form validation and state hooks |
| CSS Modules + custom components | Implementation-dependent | Implementation-dependent | Implementation-dependent | No | Yes | Yes |
| Emotion.js | N/A | N/A | N/A | Yes | N/A | Yes |
| Styled Components | N/A | N/A | N/A | Yes | N/A | Yes |

### Making components usable, flexible, maintainable and accessible

Focus on usability (developer experience), flexibility, maintainability and accessibility, with four practices:

- **Controlled and uncontrolled state:** support both, like native HTML elements. Consumers pass `value` and `onChange` for full control, or `defaultValue` to let the component manage its own state.
- **Composition over configuration:** avoid the God component that accumulates dozens of conditional props such as `hasHeader`, `showFooter` or `iconPosition`. Pass JSX through `children` and composite components, or use the compound component pattern (`Modal`, `Modal.Header`, `Modal.Body`, sharing local state through context) so consumers control layout and structure.
- **Strong TypeScript contracts:** use interfaces and generics, including discriminated unions, to make invalid states unrepresentable. Keep APIs intuitive, and extend native element types such as `React.ComponentPropsWithoutRef<'button'>` so standard HTML attributes work out of the box.
- **Accessible by default:** semantic HTML, keyboard focus and screen reader compatibility.

### HOC wrappers and custom hooks

HOC wrappers extend behaviour, enforce standards or provide shared functionality, for example theming, accessibility, analytics and error handling:

```tsx
const withTheme = (Component) => (props) => {
  const theme = useTheme();

  return <Component {...props} theme={theme} />;
};

const ThemedButton = withTheme(Button);
```

Use custom hooks for most cases and HOC wrappers for non-intrusive configuration.

| Approach | Pros | Cons |
| --- | --- | --- |
| HOC wrappers | Improves maintainability and consistency | Reduces flexibility; single point of failure; unnecessary abstraction |
| Custom hooks | Improves maintainability and consistency; less abstraction | Reduces flexibility; cannot be injected into a component without modifying it |

### Multi-tenant component registry

When the library is shared and multi-tenancy is involved, a component registry usually holds the overrides of bespoke components for specific tenants. A tenant component is a wrapper around the base component it is based on, with an additional prop or a structured layout difference. Its typing is bespoke too, and extends the typing of the base component.

## Architecture patterns

| Pattern | Pros | Cons |
| --- | --- | --- |
| Monorepo | Improves maintainability; easy CI/CD; better developer experience | Reduces scalability (a single version control repository) |
| Monolith | Simpler development; simpler CI/CD | Single point of failure; lack of scalability |
| Micro-frontends | Improves flexibility and scalability | More infrastructure; complicated CI/CD; reduced performance; duplicated dependencies |

**Micro-frontends.** When several distributed teams in an organisation use different frameworks, micro-frontends are a scalable, flexible, framework-agnostic solution, though less performant. A shell app (a light container) orchestrates several micro-apps using Webpack Module Federation, which runs React as a singleton so all the apps behave as if they share one environment. The host shell lives in its own Git repository and acts as a traffic controller: it fetches each micro-app from its CDN URL. The micro-apps can live in their own repositories, and their built bundles are uploaded to their respective CDNs. This makes micro-frontends runtime-integrated, where a modern monolith is stitched together at build time. Micro-apps commonly use a shared npm library for the global component library, and call a BFF (backend for frontend), which acts like an API gateway for the many microservices or the backend monolith.

**Web components.** When different frameworks are used across repositories, web components built with a package like Lit compile to native JS, HTML and CSS, as one micro-frontend JS file. The shell container fetches each bundle at runtime, registers the custom element, and the browser builds the HTML and the scoped CSS inside the shadow DOM. This costs runtime performance, which can be reduced with one framework per page route, lazy-loaded micro-frontends and edge caching.

Micro-frontend setups typically use one npm package for tokens and another for UI components, and use Module Federation or shared import maps to remove duplicated dependencies.

## Adoption and governance

### Adoption

Prefer incremental adoption over one big migration, with a documented rollout plan. Start with planning:

- prioritise high-value (widely used), low-risk (low complexity) components, such as buttons, inputs, typography and form controls;
- identify independent components that can be replaced, against ones with dependencies;
- align the migration with existing feature development without blocking it.

Introduce the design system:

- hold a kickoff meeting for the teams, with Storybook usage examples, the design tokens and SemVer if not already introduced;
- host developer onboarding sessions with installation instructions, using the simple high-value, low-risk components;
- name one design system leader per team to support adoption and governance.

Migrate incrementally:

- choose one team to trial the design system, gather feedback and find integration issues;
- clone and deprecate (the strangler pattern): replace components step by step, keeping the old one in case, in small SemVer releases. For example, 1.4.0 (minor) introduces the new `Button` and keeps `OldButton`, with adapters that keep existing interfaces, and new work uses the new `Button`; 1.5.0 (minor) deprecates `OldButton` while teams move over and test; 2.0.0 (major) removes `OldButton`;
- provide adapters or wrappers where needed so existing interfaces do not break, for example form validation (Formik and Zod) and general component props;
- then run a coordinated staged migration to remove the replaced legacy components, with feature flags for any anomalies.

Then measure adoption:

- take benchmarked feedback from the teams, such as satisfaction scores;
- measure accessibility, performance vitals and duplication.

### Governance

Maintainability is supported through governance:

- governance meetings review convention drift and take on feedback;
- the design system leaders of each team form the central design system team, and bring their teams' feedback;
- semantic versioning controls minor, major and patch updates.
