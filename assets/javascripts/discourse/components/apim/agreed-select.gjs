import DNativeSelect from "discourse/ui-kit/d-native-select";
import { t } from "../../lib/apim.js";

const CHOICES = ["paying", "free", "ours"];

const label = (choice) => t(`agreed.${choice}`);

// What a customer has agreed to about paying, or everyone on a plan. @unset says what it
// means to choose nothing.
export default <template>
  <DNativeSelect
    ...attributes
    @nonePlaceholder={{@unset}}
    @onChange={{@onChange}}
    @value={{@value}}
    as |select|
  >
    {{#each CHOICES as |choice|}}
      <select.Option @value={{choice}}>{{label choice}}</select.Option>
    {{/each}}
  </DNativeSelect>
</template>
