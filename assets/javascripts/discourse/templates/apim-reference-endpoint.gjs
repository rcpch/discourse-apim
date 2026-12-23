import ApimReferenceEndpoint from "../components/apim/reference-endpoint.gjs";

export default <template>
  {{! Starts afresh when moving between endpoints }}
  {{#each (array @controller.model) as |endpoint|}}
    <ApimReferenceEndpoint @endpoint={{endpoint}} />
  {{/each}}
</template>
