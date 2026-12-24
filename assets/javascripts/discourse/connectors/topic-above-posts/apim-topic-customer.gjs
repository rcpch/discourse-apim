import Component from "@glimmer/component";
import ApimCustomerSummary from "../../components/apim/customer-summary.gjs";

export default class ApimTopicCustomer extends Component {
  static shouldRender({ model }) {
    return Boolean(model.apim_customer);
  }

  <template>
    <ApimCustomerSummary @customer={{@outletArgs.model.apim_customer}} />
  </template>
}
