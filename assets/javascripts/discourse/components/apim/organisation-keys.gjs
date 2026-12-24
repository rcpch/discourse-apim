import { wrapAddress } from "../../lib/apim.js";

const several = ({ keys }) => keys.length > 1;

// An organisation's name, which opens its key. If it has several, each has its own name.
export default <template>
  {{#if (several @organisation)}}
    <strong>{{wrapAddress @organisation.name}}</strong>
    <ul class="apim-organisation-keys">
      {{#each @organisation.keys key="id" as |key|}}
        <li>
          <button
            class="apim-link"
            type="button"
            {{on "click" (fn @onOpen key)}}
          >{{wrapAddress key.title}}</button>
        </li>
      {{/each}}
    </ul>
  {{else}}
    {{#each @organisation.keys as |key|}}
      <button class="apim-link" type="button" {{on "click" (fn @onOpen key)}}>
        {{~wrapAddress @organisation.name~}}
      </button>
    {{/each}}
  {{/if}}
</template>
