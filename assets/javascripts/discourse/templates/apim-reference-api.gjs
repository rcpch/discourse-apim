import ApimReferenceApi from "../components/apim/reference-api.gjs";

export default <template>
  {{! Starts afresh when moving between APIs }}
  {{#each (array @controller.model) as |api|}}
    <ApimReferenceApi @api={{api}} />
  {{/each}}
</template>
