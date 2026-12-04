set -eu

JOB_NAME=smoke_tests
export JOB_DIR=/var/vcap/jobs/$JOB_NAME
export JQ_PACKAGE_DIR=/var/vcap/packages/jq
export PATH=$JQ_PACKAGE_DIR/bin:$PATH


<% if p('smoke_tests.app_log.enabled') %>

<%
  ingestor_host = nil
  if_link("ingestor") { |ingestor_link| ingestor_host = ingestor_link.instances.first.address }
  unless ingestor_host
    ingestor_host = p("smoke_tests.syslog_ingestor.host")
  end

  ingestor_port = nil
  if_link("ingestor") { |ingestor_link| ingestor_port = ingestor_link.p("logstash_ingestor.syslog_tls.port") }
  unless ingestor_port
    ingestor_port = p("smoke_tests.syslog_ingestor.port")
  end

  opensearch_host = p("smoke_tests.opensearch_manager.host")
  opensearch_port = p("smoke_tests.opensearch_manager.port")
  index = p("smoke_tests.index")
%>

MASTER_URL="https://<%= opensearch_host %>:<%= opensearch_port %>"
INGESTOR_HOST="<%= ingestor_host %>"
INGESTOR_PORT="<%= ingestor_port %>"
INDEX="<%= index %>*"


<% if p('smoke_tests.count_test.run') %>

MIN=<%= p('smoke_tests.count_test.minimum') %>
url="$MASTER_URL/$INDEX/_count?pretty"
query_body='{
  "query": {
    "bool": {
      "must": [
        {
          "range": {
            "<%= p('smoke_tests.count_test.time_field') %>": {
              "gte": "now-<%= p('smoke_tests.count_test.time_interval') %>",
              "lt": "now"
            }
          }
        },
        {
          "term": {
            "@index_type": "app"
          }
        }
      ]
    }
  }
}'

result=$(curl  --key ${JOB_DIR}/config/ssl/smoketest.key \
    --cert ${JOB_DIR}/config/ssl/smoketest.crt  \
    --cacert ${JOB_DIR}/config/ssl/opensearch.ca \
    $url -H "content-type: application/json" -d "$query_body" | grep count | cut -d: -f2 | sed 's/,//' )

if [[ ${result} -lt ${MIN} ]]; then
  echo "ERROR: expected at least ${MIN} documents, only got ${result}"
  exit 1
fi
<% end %>

SMOKE_ID=$(LC_ALL=C; cat /dev/urandom | tr -dc 'a-zA-Z0-9' | fold -w 32 | head -n 1)
DIFFER_SMOKE_ID=$(LC_ALL=C; cat /dev/urandom | tr -dc 'a-zA-Z0-9' | fold -w 32 | head -n 1)
JSON_MSG_SMOKE_ID=$(LC_ALL=C; cat /dev/urandom | tr -dc 'a-zA-Z0-9' | fold -w 32 | head -n 1)
JSON_AND_MESSAGE_SMOKE_ID=$(LC_ALL=C; cat /dev/urandom | tr -dc 'a-zA-Z0-9' | fold -w 32 | head -n 1)
PLAIN_MSG_SMOKE_ID=$(LC_ALL=C; cat /dev/urandom | tr -dc 'a-zA-Z0-9' | fold -w 32 | head -n 1)
PLAIN_FIELD_MSG_SMOKE_ID=$(LC_ALL=C; cat /dev/urandom | tr -dc 'a-zA-Z0-9' | fold -w 32 | head -n 1)
TRAILING_TEXT_SMOKE_ID=$(LC_ALL=C; cat /dev/urandom | tr -dc 'a-zA-Z0-9' | fold -w 32 | head -n 1)
MALFORMED_JSON_SMOKE_ID=$(LC_ALL=C; cat /dev/urandom | tr -dc 'a-zA-Z0-9' | fold -w 32 | head -n 1)
org_value="c9b54579-7056-46c3-9870-334330e9be75"
space_value="5db8fd06-ac53-4ed0-a224-b0bad2e463d2"

# 7 app-log JSON shapes, to cover @message handling in app-logmessage-app.conf:
#   1. NORMAL JSON       -- no message/msg key; @message stays the raw JSON.
#   2. JSON + NESTED MSG -- "msg" is a nested object; @message becomes valid JSON.
#   3. JSON + MESSAGE    -- structured fields + a "message" key together.
#   4. JUST MESSAGE      -- only a "message" key (the customer-reported shape).
#   5. JUST MSG (string) -- only a "msg" key holding a plain string.
#   6. JSON + TRAILING   -- a JSON object followed by free text; @message
#                            becomes the trailing text, msg/message stays in app.*.
#   7. MALFORMED JSON    -- an unbalanced leading "{"; left untouched, tagged.



# Expected http.* values after app-logmessage-app.conf's [app]->[http] renames.
method_value="GET"
host_value="api.testdata.gov"
uri_value="https://aapple.jacks"
status_text_value="yellow"
req_header_value="text/csv"
resp_header_value="application/json"
duration_text_value="1m31.087861816s"

# TEST 1 -- NORMAL JSON
MSG="{\"smoke-id\":\"${SMOKE_ID}\",\"request\":{\"method\":\"${method_value}\",\"host\":\"${host_value}\",\"uri\":\"${uri_value}\",\"headers\":{\"accept\":\"${req_header_value}\"}},\"resp_headers\":{\"content-type\":\"${resp_header_value}\"},\"status\":\"${status_text_value}\",\"duration\":\"${duration_text_value}\"}"
LOG="1090 <14>1 $(date -u +'%Y-%m-%dT%H:%M:%SZ') 0.0.0.0 d20d2020-d200-d200-d200-d20d20d20d20 [SMOKE/TEST/ERRAND/0] - [tags@47450 app_id=\"8675309e-f567-4d58-9649-ba24fad5344c\" app_name=\"smoke_tests\" organization_id=\"${org_value}\" organization_name=\"smoke-tests\" job=\"smoke_tests\" space_id=\"${space_value}\" space_name=\"app\" source_type=\"APP/PROC/WEB\"] ${MSG}"

# DIFFER LOG -- numeric status/duration should route to the numeric fields.
status_num_value="404"
duration_num_value="0.12"
DIFFER_MSG="{\"smoke-id\":\"${DIFFER_SMOKE_ID}\",\"request\":{\"method\":\"${method_value}\",\"host\":\"${host_value}\",\"uri\":\"${uri_value}\"},\"status\":${status_num_value},\"duration\":${duration_num_value}}"
DIFFER_LOG="1090 <14>1 $(date -u +'%Y-%m-%dT%H:%M:%SZ') 0.0.0.0 d20d2020-d200-d200-d200-d20d20d20d20 [SMOKE/TEST/ERRAND/0] - [tags@47450 app_id=\"8675309e-f567-4d58-9649-ba24fad5344c\" app_name=\"smoke_tests\" organization_id=\"${org_value}\" organization_name=\"smoke-tests\" job=\"smoke_tests\" space_id=\"${space_value}\" space_name=\"app\" source_type=\"APP/PROC/WEB\"] ${DIFFER_MSG}"

# TEST 2 -- JSON + NESTED MSG
json_msg_nested_field_value="nested-value"
json_msg_nested_number_value="42"
JSON_MSG_MSG="{\"smoke-id\":\"${JSON_MSG_SMOKE_ID}\",\"msg\":{\"nested_field\":\"${json_msg_nested_field_value}\",\"nested_number\":${json_msg_nested_number_value}}}"
JSON_MSG_LOG="1090 <14>1 $(date -u +'%Y-%m-%dT%H:%M:%SZ') 0.0.0.0 d20d2020-d200-d200-d200-d20d20d20d20 [SMOKE/TEST/ERRAND/0] - [tags@47450 app_id=\"8675309e-f567-4d58-9649-ba24fad5344c\" app_name=\"smoke_tests\" organization_id=\"${org_value}\" organization_name=\"smoke-tests\" job=\"smoke_tests\" space_id=\"${space_value}\" space_name=\"app\" source_type=\"APP/PROC/WEB\"] ${JSON_MSG_MSG}"

# TEST 3 -- JSON + MESSAGE
json_and_message_text_value="handled request successfully"
json_and_message_method_value="POST"
json_and_message_status_value="201"
JSON_AND_MESSAGE_MSG="{\"smoke-id\":\"${JSON_AND_MESSAGE_SMOKE_ID}\",\"message\":\"${json_and_message_text_value}\",\"request\":{\"method\":\"${json_and_message_method_value}\",\"host\":\"${host_value}\",\"uri\":\"${uri_value}\"},\"status\":${json_and_message_status_value}}"
JSON_AND_MESSAGE_LOG="1090 <14>1 $(date -u +'%Y-%m-%dT%H:%M:%SZ') 0.0.0.0 d20d2020-d200-d200-d200-d20d20d20d20 [SMOKE/TEST/ERRAND/0] - [tags@47450 app_id=\"8675309e-f567-4d58-9649-ba24fad5344c\" app_name=\"smoke_tests\" organization_id=\"${org_value}\" organization_name=\"smoke-tests\" job=\"smoke_tests\" space_id=\"${space_value}\" space_name=\"app\" source_type=\"APP/PROC/WEB\"] ${JSON_AND_MESSAGE_MSG}"

# TEST 4 -- JUST MESSAGE (customer-reported shape)
plain_msg_text_value="hello smoke test message"
PLAIN_MSG_MSG="{\"smoke-id\":\"${PLAIN_MSG_SMOKE_ID}\",\"message\":\"${plain_msg_text_value}\",\"level\":\"info\"}"
PLAIN_MSG_LOG="1090 <14>1 $(date -u +'%Y-%m-%dT%H:%M:%SZ') 0.0.0.0 d20d2020-d200-d200-d200-d20d20d20d20 [SMOKE/TEST/ERRAND/0] - [tags@47450 app_id=\"8675309e-f567-4d58-9649-ba24fad5344c\" app_name=\"smoke_tests\" organization_id=\"${org_value}\" organization_name=\"smoke-tests\" job=\"smoke_tests\" space_id=\"${space_value}\" space_name=\"app\" source_type=\"APP/PROC/WEB\"] ${PLAIN_MSG_MSG}"

# TEST 5 -- JUST MSG (plain string)
plain_field_msg_text_value="jason rocks"
PLAIN_FIELD_MSG_MSG="{\"smoke-id\":\"${PLAIN_FIELD_MSG_SMOKE_ID}\",\"msg\":\"${plain_field_msg_text_value}\"}"
PLAIN_FIELD_MSG_LOG="1090 <14>1 $(date -u +'%Y-%m-%dT%H:%M:%SZ') 0.0.0.0 d20d2020-d200-d200-d200-d20d20d20d20 [SMOKE/TEST/ERRAND/0] - [tags@47450 app_id=\"8675309e-f567-4d58-9649-ba24fad5344c\" app_name=\"smoke_tests\" organization_id=\"${org_value}\" organization_name=\"smoke-tests\" job=\"smoke_tests\" space_id=\"${space_value}\" space_name=\"app\" source_type=\"APP/PROC/WEB\"] ${PLAIN_FIELD_MSG_MSG}"

# TEST 6 -- JSON + TRAILING TEXT: {"msg":"apple"} Jason rocks -> @message="Jason rocks", app.msg="apple"
trailing_text_msg_value="apple"
trailing_text_trailing_value="Jason rocks"
TRAILING_TEXT_MSG="{\"smoke-id\":\"${TRAILING_TEXT_SMOKE_ID}\",\"msg\":\"${trailing_text_msg_value}\"} ${trailing_text_trailing_value}"
TRAILING_TEXT_LOG="1090 <14>1 $(date -u +'%Y-%m-%dT%H:%M:%SZ') 0.0.0.0 d20d2020-d200-d200-d200-d20d20d20d20 [SMOKE/TEST/ERRAND/0] - [tags@47450 app_id=\"8675309e-f567-4d58-9649-ba24fad5344c\" app_name=\"smoke_tests\" organization_id=\"${org_value}\" organization_name=\"smoke-tests\" job=\"smoke_tests\" space_id=\"${space_value}\" space_name=\"app\" source_type=\"APP/PROC/WEB\"] ${TRAILING_TEXT_MSG}"

# TEST 7 -- MALFORMED JSON (unbalanced brace): left untouched, tagged unknown_msg_format.
MALFORMED_JSON_MSG="{\"smoke-id\":\"${MALFORMED_JSON_SMOKE_ID}\",\"msg\":\"apple\""
MALFORMED_JSON_LOG="1090 <14>1 $(date -u +'%Y-%m-%dT%H:%M:%SZ') 0.0.0.0 d20d2020-d200-d200-d200-d20d20d20d20 [SMOKE/TEST/ERRAND/0] - [tags@47450 app_id=\"8675309e-f567-4d58-9649-ba24fad5344c\" app_name=\"smoke_tests\" organization_id=\"${org_value}\" organization_name=\"smoke-tests\" job=\"smoke_tests\" space_id=\"${space_value}\" space_name=\"app\" source_type=\"APP/PROC/WEB\"] ${MALFORMED_JSON_MSG}"

<% if p('smoke_tests.tls.use_tls') %>
INGEST="openssl s_client -cert $JOB_DIR/config/ssl/ingestor.crt -key $JOB_DIR/config/ssl/ingestor.key -CAfile ${JOB_DIR}/config/ssl/opensearch.ca -connect $INGESTOR_HOST:$INGESTOR_PORT"
<% else %>
INGEST="nc -q 5 $INGESTOR_HOST $INGESTOR_PORT"
<% end %>

# Send the log
echo "SENDING APP LOG :$LOG"
echo "$LOG" | $INGEST > /dev/null

# Send the differ log at the same time.
echo "SENDING DIFFER LOG :$DIFFER_LOG"
echo "$DIFFER_LOG" | $INGEST > /dev/null

# Send the json msg log at the same time.
echo "SENDING JSON MSG LOG :$JSON_MSG_LOG"
echo "$JSON_MSG_LOG" | $INGEST > /dev/null

# Send the json and message log at the same time.
echo "SENDING JSON AND MESSAGE LOG :$JSON_AND_MESSAGE_LOG"
echo "$JSON_AND_MESSAGE_LOG" | $INGEST > /dev/null

# Send the plain msg log at the same time.
echo "SENDING PLAIN MSG LOG :$PLAIN_MSG_LOG"
echo "$PLAIN_MSG_LOG" | $INGEST > /dev/null

# Send the plain field msg log at the same time.
echo "SENDING PLAIN FIELD MSG LOG :$PLAIN_FIELD_MSG_LOG"
echo "$PLAIN_FIELD_MSG_LOG" | $INGEST > /dev/null

# Send the trailing text log at the same time.
echo "SENDING TRAILING TEXT LOG :$TRAILING_TEXT_LOG"
echo "$TRAILING_TEXT_LOG" | $INGEST > /dev/null

# Send the malformed json log at the same time.
echo "SENDING MALFORMED JSON LOG :$MALFORMED_JSON_LOG"
echo "$MALFORMED_JSON_LOG" | $INGEST > /dev/null

# Polling configuration
TRIES=${1:-300}  # Default to 300 seconds if not specified
SLEEP=5

# Poll once for all 8 documents instead of waiting on each one in sequence.
found_main=0
found_differ=0
found_json_msg=0
found_json_and_message=0
found_plain_msg=0
found_plain_field_msg=0
found_trailing_text=0
found_malformed_json=0

echo -n "Polling for $TRIES seconds for all 8 app-log documents"


while [ $TRIES -gt 0 ]; do
  if [ "$found_main" -eq 0 ]; then
    result=$(curl --key ${JOB_DIR}/config/ssl/smoketest.key \
      --cert ${JOB_DIR}/config/ssl/smoketest.crt  \
      --cacert ${JOB_DIR}/config/ssl/opensearch.ca \
      -s $MASTER_URL/_search?q=$SMOKE_ID)
    if [[ $result == *"$SMOKE_ID"* ]]; then
      found_main=1
      echo -e "\nSUCCESS: Found normal json log containing $SMOKE_ID"
    fi
  fi

  if [ "$found_differ" -eq 0 ]; then
    differ_result=$(curl --key ${JOB_DIR}/config/ssl/smoketest.key \
      --cert ${JOB_DIR}/config/ssl/smoketest.crt  \
      --cacert ${JOB_DIR}/config/ssl/opensearch.ca \
      -s $MASTER_URL/_search?q=$DIFFER_SMOKE_ID)
    if [[ $differ_result == *"$DIFFER_SMOKE_ID"* ]]; then
      found_differ=1
      echo -e "\nSUCCESS: Found differ log containing $DIFFER_SMOKE_ID"
    fi
  fi

  if [ "$found_json_msg" -eq 0 ]; then
    json_msg_result=$(curl --key ${JOB_DIR}/config/ssl/smoketest.key \
      --cert ${JOB_DIR}/config/ssl/smoketest.crt  \
      --cacert ${JOB_DIR}/config/ssl/opensearch.ca \
      -s $MASTER_URL/_search?q=$JSON_MSG_SMOKE_ID)
    if [[ $json_msg_result == *"$JSON_MSG_SMOKE_ID"* ]]; then
      found_json_msg=1
      echo -e "\nSUCCESS: Found json msg log containing $JSON_MSG_SMOKE_ID"
    fi
  fi

  if [ "$found_json_and_message" -eq 0 ]; then
    json_and_message_result=$(curl --key ${JOB_DIR}/config/ssl/smoketest.key \
      --cert ${JOB_DIR}/config/ssl/smoketest.crt  \
      --cacert ${JOB_DIR}/config/ssl/opensearch.ca \
      -s $MASTER_URL/_search?q=$JSON_AND_MESSAGE_SMOKE_ID)
    if [[ $json_and_message_result == *"$JSON_AND_MESSAGE_SMOKE_ID"* ]]; then
      found_json_and_message=1
      echo -e "\nSUCCESS: Found json and message log containing $JSON_AND_MESSAGE_SMOKE_ID"
    fi
  fi

  if [ "$found_plain_msg" -eq 0 ]; then
    plain_msg_result=$(curl --key ${JOB_DIR}/config/ssl/smoketest.key \
      --cert ${JOB_DIR}/config/ssl/smoketest.crt  \
      --cacert ${JOB_DIR}/config/ssl/opensearch.ca \
      -s $MASTER_URL/_search?q=$PLAIN_MSG_SMOKE_ID)
    if [[ $plain_msg_result == *"$PLAIN_MSG_SMOKE_ID"* ]]; then
      found_plain_msg=1
      echo -e "\nSUCCESS: Found plain msg log containing $PLAIN_MSG_SMOKE_ID"
    fi
  fi

  if [ "$found_plain_field_msg" -eq 0 ]; then
    plain_field_msg_result=$(curl --key ${JOB_DIR}/config/ssl/smoketest.key \
      --cert ${JOB_DIR}/config/ssl/smoketest.crt  \
      --cacert ${JOB_DIR}/config/ssl/opensearch.ca \
      -s $MASTER_URL/_search?q=$PLAIN_FIELD_MSG_SMOKE_ID)
    if [[ $plain_field_msg_result == *"$PLAIN_FIELD_MSG_SMOKE_ID"* ]]; then
      found_plain_field_msg=1
      echo -e "\nSUCCESS: Found plain field msg log containing $PLAIN_FIELD_MSG_SMOKE_ID"
    fi
  fi

  if [ "$found_trailing_text" -eq 0 ]; then
    trailing_text_result=$(curl --key ${JOB_DIR}/config/ssl/smoketest.key \
      --cert ${JOB_DIR}/config/ssl/smoketest.crt  \
      --cacert ${JOB_DIR}/config/ssl/opensearch.ca \
      -s $MASTER_URL/_search?q=$TRAILING_TEXT_SMOKE_ID)
    if [[ $trailing_text_result == *"$TRAILING_TEXT_SMOKE_ID"* ]]; then
      found_trailing_text=1
      echo -e "\nSUCCESS: Found trailing text log containing $TRAILING_TEXT_SMOKE_ID"
    fi
  fi

  if [ "$found_malformed_json" -eq 0 ]; then
    malformed_json_result=$(curl --key ${JOB_DIR}/config/ssl/smoketest.key \
      --cert ${JOB_DIR}/config/ssl/smoketest.crt  \
      --cacert ${JOB_DIR}/config/ssl/opensearch.ca \
      -s $MASTER_URL/_search?q=$MALFORMED_JSON_SMOKE_ID)
    if [[ $malformed_json_result == *"$MALFORMED_JSON_SMOKE_ID"* ]]; then
      found_malformed_json=1
      echo -e "\nSUCCESS: Found malformed json log containing $MALFORMED_JSON_SMOKE_ID"
    fi
  fi

  if [ "$found_main" -eq 1 ] && [ "$found_differ" -eq 1 ] && [ "$found_json_msg" -eq 1 ] && [ "$found_json_and_message" -eq 1 ] && [ "$found_plain_msg" -eq 1 ] && [ "$found_plain_field_msg" -eq 1 ] && [ "$found_trailing_text" -eq 1 ] && [ "$found_malformed_json" -eq 1 ]; then
    break
  fi


  sleep $SLEEP
  echo -n "."
  TRIES=$((TRIES-SLEEP))
done

errors=0

# TEST 1 -- NORMAL JSON
if [ "$found_main" -eq 1 ]; then
  org_opensearch=$(echo "$result" | jq -r '.hits.hits[0]._source["@cf"]["org_id"]')
  space_opensearch=$(echo "$result" | jq -r '.hits.hits[0]._source["@cf"]["space_id"]')

  method_opensearch=$(echo "$result" | jq -r '.hits.hits[0]._source["http"]["request"]["method"] // "null"')
  host_opensearch=$(echo "$result" | jq -r '.hits.hits[0]._source["http"]["request"]["host"] // "null"')
  uri_opensearch=$(echo "$result" | jq -r '.hits.hits[0]._source["http"]["request"]["uri"] // "null"')
  status_text_opensearch=$(echo "$result" | jq -r '.hits.hits[0]._source["http"]["request"]["status_text"] // "null"')
  duration_text_opensearch=$(echo "$result" | jq -r '.hits.hits[0]._source["http"]["request"]["duration_text"] // "null"')
  req_header_opensearch=$(echo "$result" | jq -r '.hits.hits[0]._source["http"]["request"]["headers"]["details"]["accept"] // "null"')
  resp_header_opensearch=$(echo "$result" | jq -r '.hits.hits[0]._source["http"]["response"]["headers"]["details"]["content-type"] // "null"')
  normal_json_message_type=$(echo "$result" | jq -r '.hits.hits[0]._source["@message"] | type')
  normal_json_message_opensearch=$(echo "$result" | jq -r '.hits.hits[0]._source["@message"] // "null"')

  if [[ "$org_opensearch" == "$org_value" && "$space_opensearch" == "$space_value" ]]; then
    echo "SUCCESS: App Log contains 'org id' and 'space id' fields."
  else
    echo "ERROR: APP Log does not contain both 'space id' and 'org id' fields."
    errors=$((errors + 1))
  fi

  if [[ "$method_opensearch" == "$method_value" ]]; then
    echo "SUCCESS: http.request.method matches expected value '$method_value'."
  else
    echo "ERROR: http.request.method mismatch. Expected '$method_value', got '$method_opensearch'."
    errors=$((errors + 1))
  fi

  if [[ "$host_opensearch" == "$host_value" ]]; then
    echo "SUCCESS: http.request.host matches expected value '$host_value'."
  else
    echo "ERROR: http.request.host mismatch. Expected '$host_value', got '$host_opensearch'."
    errors=$((errors + 1))
  fi

  if [[ "$uri_opensearch" == "$uri_value" ]]; then
    echo "SUCCESS: http.request.uri matches expected value '$uri_value'."
  else
    echo "ERROR: http.request.uri mismatch. Expected '$uri_value', got '$uri_opensearch'."
    errors=$((errors + 1))
  fi

  if [[ "$status_text_opensearch" == "$status_text_value" ]]; then
    echo "SUCCESS: http.request.status_text matches expected value '$status_text_value'."
  else
    echo "ERROR: http.request.status_text mismatch. Expected '$status_text_value', got '$status_text_opensearch'."
    errors=$((errors + 1))
  fi

  if [[ "$duration_text_opensearch" == "$duration_text_value" ]]; then
    echo "SUCCESS: http.request.duration_text matches expected value '$duration_text_value'."
  else
    echo "ERROR: http.request.duration_text mismatch. Expected '$duration_text_value', got '$duration_text_opensearch'."
    errors=$((errors + 1))
  fi

  if [[ "$req_header_opensearch" == "$req_header_value" ]]; then
    echo "SUCCESS: http.request.headers.details.accept matches expected value '$req_header_value'."
  else
    echo "ERROR: http.request.headers.details.accept mismatch. Expected '$req_header_value', got '$req_header_opensearch'."
    errors=$((errors + 1))
  fi

  if [[ "$resp_header_opensearch" == "$resp_header_value" ]]; then
    echo "SUCCESS: http.response.headers.details.content-type matches expected value '$resp_header_value'."
  else
    echo "ERROR: http.response.headers.details.content-type mismatch. Expected '$resp_header_value', got '$resp_header_opensearch'."
    errors=$((errors + 1))
  fi

  # No message/msg key was sent, so @message should stay the raw JSON, as a string (not an array).
  if [[ "$normal_json_message_type" == "string" ]]; then
    echo "SUCCESS: normal json log @message is a scalar string, not an array."
  else
    echo "ERROR: normal json log @message is type '$normal_json_message_type', expected 'string'."
    errors=$((errors + 1))
  fi

  if [[ "$normal_json_message_opensearch" == *"$SMOKE_ID"* && "$normal_json_message_opensearch" == *"$method_value"* ]]; then
    echo "SUCCESS: normal json log @message retains the original JSON content."
  else
    echo "ERROR: normal json log @message did not retain the original JSON content. Got '$normal_json_message_opensearch'."
    errors=$((errors + 1))
  fi
else
  echo "ERROR: could not find normal json log containing: $SMOKE_ID"
  errors=$((errors + 1))
fi

# DIFFER LOG -- numeric status/duration should land in the numeric fields, not the *_text ones.
if [ "$found_differ" -eq 1 ]; then
  status_num_opensearch=$(echo "$differ_result" | jq -r '.hits.hits[0]._source["http"]["request"]["status"] // "null"')
  status_text_from_num=$(echo "$differ_result" | jq -r '.hits.hits[0]._source["http"]["request"]["status_text"] // "null"')
  duration_num_opensearch=$(echo "$differ_result" | jq -r '.hits.hits[0]._source["http"]["request"]["duration"] // "null"')
  duration_text_from_num=$(echo "$differ_result" | jq -r '.hits.hits[0]._source["http"]["request"]["duration_text"] // "null"')

  if [[ "$status_num_opensearch" == "$status_num_value" ]]; then
    echo "SUCCESS: differ log numeric http.request.status matches expected value '$status_num_value'."
  else
    echo "ERROR: differ log numeric http.request.status mismatch. Expected '$status_num_value', got '$status_num_opensearch'."
    errors=$((errors + 1))
  fi

  if [[ "$status_text_from_num" == "null" ]]; then
    echo "SUCCESS: differ log numeric status did not leak into http.request.status_text."
  else
    echo "ERROR: differ log numeric status leaked into http.request.status_text ('$status_text_from_num')."
    errors=$((errors + 1))
  fi

  if [[ "$duration_num_opensearch" == "$duration_num_value" ]]; then
    echo "SUCCESS: differ log numeric http.request.duration matches expected value '$duration_num_value'."
  else
    echo "ERROR: differ log numeric http.request.duration mismatch. Expected '$duration_num_value', got '$duration_num_opensearch'."
    errors=$((errors + 1))
  fi

  if [[ "$duration_text_from_num" == "null" ]]; then
    echo "SUCCESS: differ log numeric duration did not leak into http.request.duration_text."
  else
    echo "ERROR: differ log numeric duration leaked into http.request.duration_text ('$duration_text_from_num')."
    errors=$((errors + 1))
  fi
else
  echo "ERROR: could not find differ log containing: $DIFFER_SMOKE_ID"
  errors=$((errors + 1))
fi

# TEST 2 -- JSON + NESTED MSG
if [ "$found_json_msg" -eq 1 ]; then
  json_msg_message_opensearch=$(echo "$json_msg_result" | jq -r '.hits.hits[0]._source["@message"] // "null"')
  json_msg_message_type=$(echo "$json_msg_result" | jq -r '.hits.hits[0]._source["@message"] | type')

  if [[ "$json_msg_message_type" == "string" ]]; then
    echo "SUCCESS: json msg log @message is a scalar string, not an array."
  else
    echo "ERROR: json msg log @message is type '$json_msg_message_type', expected 'string'."
    errors=$((errors + 1))
  fi

  if [[ "$json_msg_message_opensearch" == *"$json_msg_nested_field_value"* && "$json_msg_message_opensearch" == *"$json_msg_nested_number_value"* ]]; then
    echo "SUCCESS: json msg log @message contains stringified nested msg object."
  else
    echo "ERROR: json msg log @message did not contain expected nested msg content. Got '$json_msg_message_opensearch'."
    errors=$((errors + 1))
  fi

  # Must be valid JSON (key:value), not Ruby's hash-rocket syntax (key=>value).
  if [[ "$json_msg_message_opensearch" == *"\"nested_field\":"* ]]; then
    echo "SUCCESS: json msg log @message serializes the nested msg object as valid JSON."
  else
    echo "ERROR: json msg log @message did not serialize the nested msg object as valid JSON. Got '$json_msg_message_opensearch'."
    errors=$((errors + 1))
  fi
else
  echo "ERROR: could not find json msg log containing: $JSON_MSG_SMOKE_ID"
  errors=$((errors + 1))
fi

# TEST 3 -- JSON + MESSAGE
if [ "$found_json_and_message" -eq 1 ]; then
  json_and_message_message_opensearch=$(echo "$json_and_message_result" | jq -r '.hits.hits[0]._source["@message"] // "null"')
  json_and_message_message_type=$(echo "$json_and_message_result" | jq -r '.hits.hits[0]._source["@message"] | type')
  json_and_message_method_opensearch=$(echo "$json_and_message_result" | jq -r '.hits.hits[0]._source["http"]["request"]["method"] // "null"')
  json_and_message_status_opensearch=$(echo "$json_and_message_result" | jq -r '.hits.hits[0]._source["http"]["request"]["status"] // "null"')

  if [[ "$json_and_message_message_type" == "string" ]]; then
    echo "SUCCESS: json and message log @message is a scalar string, not an array."
  else
    echo "ERROR: json and message log @message is type '$json_and_message_message_type', expected 'string'."
    errors=$((errors + 1))
  fi

  if [[ "$json_and_message_message_opensearch" == "$json_and_message_text_value" ]]; then
    echo "SUCCESS: json and message log @message matches expected extracted text exactly: '$json_and_message_text_value'."
  else
    echo "ERROR: json and message log @message mismatch. Expected exactly '$json_and_message_text_value', got '$json_and_message_message_opensearch'."
    errors=$((errors + 1))
  fi

  if [[ "$json_and_message_method_opensearch" == "$json_and_message_method_value" ]]; then
    echo "SUCCESS: json and message log http.request.method matches expected value '$json_and_message_method_value'."
  else
    echo "ERROR: json and message log http.request.method mismatch. Expected '$json_and_message_method_value', got '$json_and_message_method_opensearch'."
    errors=$((errors + 1))
  fi

  if [[ "$json_and_message_status_opensearch" == "$json_and_message_status_value" ]]; then
    echo "SUCCESS: json and message log http.request.status matches expected value '$json_and_message_status_value'."
  else
    echo "ERROR: json and message log http.request.status mismatch. Expected '$json_and_message_status_value', got '$json_and_message_status_opensearch'."
    errors=$((errors + 1))
  fi
else
  echo "ERROR: could not find json and message log containing: $JSON_AND_MESSAGE_SMOKE_ID"
  errors=$((errors + 1))
fi

# TEST 4 -- JUST MESSAGE (primary regression guard for the @message array/comma-join bug)
if [ "$found_plain_msg" -eq 1 ]; then
  plain_msg_message_opensearch=$(echo "$plain_msg_result" | jq -r '.hits.hits[0]._source["@message"] // "null"')
  plain_msg_message_type=$(echo "$plain_msg_result" | jq -r '.hits.hits[0]._source["@message"] | type')
  plain_msg_raw_opensearch=$(echo "$plain_msg_result" | jq -r '.hits.hits[0]._source["@raw"] // "null"')

  # Must be a scalar string, not an array (the comma-join bug produces
  # [raw_json, extracted_text]).
  if [[ "$plain_msg_message_type" == "string" ]]; then
    echo "SUCCESS: plain msg log @message is a scalar string, not an array."
  else
    echo "ERROR: plain msg log @message is type '$plain_msg_message_type', expected 'string'."
    errors=$((errors + 1))
  fi

  # Must be exactly the extracted text, not the raw JSON.
  if [[ "$plain_msg_message_opensearch" == "$plain_msg_text_value" ]]; then
    echo "SUCCESS: plain msg log @message matches expected extracted text exactly: '$plain_msg_text_value'."
  else
    echo "ERROR: plain msg log @message mismatch. Expected exactly '$plain_msg_text_value', got '$plain_msg_message_opensearch'."
    errors=$((errors + 1))
  fi

  # @raw should retain the original JSON payload.
  if [[ "$plain_msg_raw_opensearch" == *"$PLAIN_MSG_SMOKE_ID"* && "$plain_msg_raw_opensearch" == *"\"message\""* ]]; then
    echo "SUCCESS: plain msg log @raw retains the original JSON payload."
  else
    echo "ERROR: plain msg log @raw did not retain the original JSON payload. Got '$plain_msg_raw_opensearch'."
    errors=$((errors + 1))
  fi
else
  echo "ERROR: could not find plain msg log containing: $PLAIN_MSG_SMOKE_ID"
  errors=$((errors + 1))
fi

# TEST 5 -- JUST MSG (plain string): @message should be exactly the msg text,
# with no serialization and no app_message_object_serialized tag (that path
# is only for nested objects, see TEST 2).
if [ "$found_plain_field_msg" -eq 1 ]; then
  plain_field_msg_message_opensearch=$(echo "$plain_field_msg_result" | jq -r '.hits.hits[0]._source["@message"] // "null"')
  plain_field_msg_message_type=$(echo "$plain_field_msg_result" | jq -r '.hits.hits[0]._source["@message"] | type')
  plain_field_msg_tags=$(echo "$plain_field_msg_result" | jq -r '.hits.hits[0]._source["tags"] // [] | join(",")')

  if [[ "$plain_field_msg_message_type" == "string" ]]; then
    echo "SUCCESS: plain field msg log @message is a scalar string, not an array."
  else
    echo "ERROR: plain field msg log @message is type '$plain_field_msg_message_type', expected 'string'."
    errors=$((errors + 1))
  fi

  if [[ "$plain_field_msg_message_opensearch" == "$plain_field_msg_text_value" ]]; then
    echo "SUCCESS: plain field msg log @message matches expected text exactly: '$plain_field_msg_text_value'."
  else
    echo "ERROR: plain field msg log @message mismatch. Expected exactly '$plain_field_msg_text_value', got '$plain_field_msg_message_opensearch'."
    errors=$((errors + 1))
  fi

  if [[ "$plain_field_msg_tags" != *"app_message_object_serialized"* ]]; then
    echo "SUCCESS: plain field msg log was not tagged app_message_object_serialized (msg was a plain string, not an object)."
  else
    echo "ERROR: plain field msg log was unexpectedly tagged app_message_object_serialized for a plain-string msg."
    errors=$((errors + 1))
  fi
else
  echo "ERROR: could not find plain field msg log containing: $PLAIN_FIELD_MSG_SMOKE_ID"
  errors=$((errors + 1))
fi

# TEST 6 -- JSON + TRAILING TEXT: {"msg":"apple"} Jason rocks
# -> @message should be exactly the trailing text ("Jason rocks"), and
# app.msg should still hold "apple" (not promoted/removed, since there
# was trailing text to use for @message instead).
if [ "$found_trailing_text" -eq 1 ]; then
  trailing_text_message_opensearch=$(echo "$trailing_text_result" | jq -r '.hits.hits[0]._source["@message"] // "null"')
  trailing_text_message_type=$(echo "$trailing_text_result" | jq -r '.hits.hits[0]._source["@message"] | type')
  trailing_text_app_msg_opensearch=$(echo "$trailing_text_result" | jq -r '.hits.hits[0]._source["app"]["msg"] // "null"')

  if [[ "$trailing_text_message_type" == "string" ]]; then
    echo "SUCCESS: trailing text log @message is a scalar string, not an array."
  else
    echo "ERROR: trailing text log @message is type '$trailing_text_message_type', expected 'string'."
    errors=$((errors + 1))
  fi

  if [[ "$trailing_text_message_opensearch" == "$trailing_text_trailing_value" ]]; then
    echo "SUCCESS: trailing text log @message matches expected trailing text exactly: '$trailing_text_trailing_value'."
  else
    echo "ERROR: trailing text log @message mismatch. Expected exactly '$trailing_text_trailing_value', got '$trailing_text_message_opensearch'."
    errors=$((errors + 1))
  fi

  if [[ "$trailing_text_app_msg_opensearch" == "$trailing_text_msg_value" ]]; then
    echo "SUCCESS: trailing text log app.msg still holds '$trailing_text_msg_value' (not promoted/removed)."
  else
    echo "ERROR: trailing text log app.msg mismatch. Expected '$trailing_text_msg_value', got '$trailing_text_app_msg_opensearch'."
    errors=$((errors + 1))
  fi
else
  echo "ERROR: could not find trailing text log containing: $TRAILING_TEXT_SMOKE_ID"
  errors=$((errors + 1))
fi

# TEST 7 -- MALFORMED JSON (unbalanced brace): the leading "{" never closes,
# so parsing should fail cleanly -- @message stays the full raw line
# untouched, and the event is tagged unknown_msg_format (not left
# half-parsed or crashing the pipeline).
if [ "$found_malformed_json" -eq 1 ]; then
  malformed_json_message_opensearch=$(echo "$malformed_json_result" | jq -r '.hits.hits[0]._source["@message"] // "null"')
  malformed_json_tags=$(echo "$malformed_json_result" | jq -r '.hits.hits[0]._source["tags"] // [] | join(",")')

  if [[ "$malformed_json_message_opensearch" == "$MALFORMED_JSON_MSG" ]]; then
    echo "SUCCESS: malformed json log @message is left as the full untouched raw line."
  else
    echo "ERROR: malformed json log @message mismatch. Expected the raw line '$MALFORMED_JSON_MSG', got '$malformed_json_message_opensearch'."
    errors=$((errors + 1))
  fi

  if [[ "$malformed_json_tags" == *"unknown_msg_format"* ]]; then
    echo "SUCCESS: malformed json log was tagged unknown_msg_format."
  else
    echo "ERROR: malformed json log was not tagged unknown_msg_format. Tags: '$malformed_json_tags'."
    errors=$((errors + 1))
  fi
else
  echo "ERROR: could not find malformed json log containing: $MALFORMED_JSON_SMOKE_ID"
  errors=$((errors + 1))
fi

if [[ $errors -eq 0 ]]; then
  echo "SUCCESS: App Log contains all expected http.* fields across all 7 JSON shapes."
  exit 0
else
  echo "ERROR: App Log failed $errors validation(s) across all 7 JSON shapes."

  exit 1
fi

<% end %>
