import { t } from "../../lib/apim.js";

// Where an API is, and what every call to it needs
export default <template>
  <dl class="apim-connection">
    <dt>{{t "connect.address"}}</dt>
    <dd><code>{{@api.base_url}}</code></dd>
    {{#if @api.version_query}}
      <dt>{{t "connect.version_query"}}</dt>
      <dd><code>?{{@api.version_query}}</code></dd>
    {{/if}}
    {{#if @api.key_header}}
      <dt>{{t "connect.header"}}</dt>
      <dd><code>{{@api.key_header}}</code></dd>
    {{/if}}
    {{#if @api.version_header}}
      <dt>{{t "connect.version_header"}}</dt>
      <dd><code>{{@api.version_header}}</code></dd>
    {{/if}}
  </dl>
</template>
