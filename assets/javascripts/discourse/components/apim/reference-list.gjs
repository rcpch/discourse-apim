import getURL from "discourse/lib/get-url";
import { t } from "../../lib/apim.js";

const endpoints = (api) =>
  t("reference.endpoints_count", { count: api.endpoints });

export default <template>
  <div class="apim-page apim-reference">
    <h1 class="apim-reference__title">{{t "reference.title"}}</h1>
    <ul class="apim-apis">
      {{#each @apis as |api|}}
        <li>
          <h2><a href={{getURL api.path}}>{{api.name}}</a></h2>
          {{#if api.summary}}
            <p>{{api.summary}}</p>
          {{/if}}
          <p class="apim-note">
            {{endpoints api}}
            {{#if api.restricted}}
              ({{t "reference.restricted"}})
            {{/if}}
          </p>
        </li>
      {{/each}}
    </ul>
  </div>
</template>
