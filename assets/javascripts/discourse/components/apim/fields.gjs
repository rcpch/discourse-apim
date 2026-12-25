import { trustHTML } from "@ember/template";
import { joinList, t } from "../../lib/apim.js";

const show = (value) =>
  typeof value === "string" ? value : JSON.stringify(value);

// What a value can be, other than its type
function describe(field) {
  const { allowed, minimum, maximum, min_length, max_length } = field;
  const has = (value) => value !== undefined;

  return [
    allowed && t("fields.allowed", { values: joinList(...allowed.map(show)) }),
    has(minimum) && t("fields.minimum", { value: minimum }),
    has(maximum) && t("fields.maximum", { value: maximum }),
    has(min_length) && t("fields.min_length", { count: min_length }),
    has(max_length) && t("fields.max_length", { count: max_length }),
    field.pattern && t("fields.pattern", { value: field.pattern }),
    has(field.default) && t("fields.default", { value: show(field.default) }),
    has(field.example) && t("fields.example", { value: show(field.example) }),
  ].filter(Boolean);
}

// Parameters, or what's in a request or response
export default <template>
  <ul class="apim-list apim-fields">
    {{#each @fields as |field|}}
      <li class="apim-list__row">
        <code class="apim-fields__name">{{#if field.within}}<span
              class="apim-fields__within"
            >{{field.within}}.</span>{{/if}}{{field.name}}</code>
        <span class="apim-note">{{field.type}}</span>
        {{#if (and field.required (not @response))}}
          <span class="apim-fields__required">{{t "fields.required"}}</span>
        {{/if}}
        {{#if field.description}}
          <div class="apim-prose">{{trustHTML field.description}}</div>
        {{/if}}
        {{#each (describe field) as |fact|}}
          <span class="apim-fields__fact">{{fact}}</span>
        {{/each}}
      </li>
    {{/each}}
  </ul>
</template>
