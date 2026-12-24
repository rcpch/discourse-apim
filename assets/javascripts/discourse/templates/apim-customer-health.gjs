import ApimCustomerHealth from "../components/apim/customer-health.gjs";

export default <template>
  <ApimCustomerHealth @data={{@controller.model}} />
</template>
