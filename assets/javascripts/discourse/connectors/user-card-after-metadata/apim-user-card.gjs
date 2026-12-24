import Component from "@glimmer/component";
import ApimCustomerSummary from "../../components/apim/customer-summary.gjs";

export default class ApimUserCard extends Component {
  static shouldRender({ user }) {
    return Boolean(user.apim_customer);
  }

  <template>
    <ApimCustomerSummary @customer={{@outletArgs.user.apim_customer}} />
  </template>
}
