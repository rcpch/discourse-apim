export default function () {
  this.route("apim");
  this.route("apim-follow-up", { path: "/apim/follow-up" });
  this.route("apim-customer-health", { path: "/apim/customer-health" });
  this.route("apim-usage", { path: "/apim/usage" });
  this.route("apim-api-health", { path: "/apim/api-health" });
  this.route("apim-reference", { path: "/apim/reference" });
  this.route("apim-reference-api", { path: "/apim/reference/:api" });
  this.route("apim-reference-endpoint", {
    path: "/apim/reference/:api/:endpoint",
  });
}
