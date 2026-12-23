import ApimOwnerPage from "../../components/apim/owner-page.gjs";

export default <template>
  <section class="user-content" id="user-content">
    {{! Starts afresh when moving between people or groups }}
    {{#each (array @controller.model) as |model|}}
      <ApimOwnerPage @data={{model.data}} @query={{model.query}} />
    {{/each}}
  </section>
</template>
