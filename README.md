# Graduation Project: System Administrator Role - `Skvortsov A.R.`

## Project Assignment
The original project requirements and assignment brief can be accessed via the following link: https://github.com/netology-code/sys-diplom/tree/diplom-zabbix

---

## Solution & Architecture Overview

### Web Infrastructure & Load Balancing

* Deployed a total of **6 virtual machines (VMs)** to handle different architectural layers.
* **Network Isolation:** Placed Web and Elasticsearch servers inside private subnets for enhanced security.
* **Public Services:** Positioned Zabbix, Kibana, and the Application Load Balancer (ALB) inside public subnets.
* **High Availability:** Deployed Web servers (`web-1` and `web-2`) across different Availability Zones (AZs) to prevent a single point of failure.

![VM](materials/vm/01.png)

**Nginx Installation:**

![web-server-1](materials/nginx/01.png)

![web-server-2](materials/nginx/02.png)

#### Load Balancer Configuration Steps:

1. **Target Group:** Created a Target Group and registered both web server VMs into it.

![tg-group](materials/balancer/01.png)

2. **Backend Group:** Created a Backend Group mapped to the previously configured Target Group. Configured an HTTP health check targeting the root path (`/`) on port 80.

![web-backend](materials/balancer/02.png)

3. **HTTP Router:** Created an HTTP Router with the path set to `/` and routed traffic directly to the Backend Group.

![web-router](materials/balancer/03.png)

4. **Application Load Balancer (ALB):** Deployed the ALB to distribute traffic dynamically across the web servers. Linked the HTTP Router and added an HTTP listener on port 80 (auto type).

![web-router](materials/balancer/04.png)

#### Connectivity Testing:

Verified the infrastructure backend distribution using `curl`:
```bash
curl -v <ALB_PUBLIC_IP>:80
```

![web-router](materials/balancer/05.png)

---

### Monitoring (Zabbix)

1. Deployed a dedicated VM and installed **Zabbix Server**. Installed **Zabbix Agent** on every VM across the infrastructure, configuring them to stream metrics actively to the central Zabbix instance.
   * **Access Credentials:**
     * Web Site: http://89.169.156.132:8080/
     * Login: Admin
     * Password: zabbix

![zabbix](materials/zabbix/01.png)

2. Built comprehensive dashboards following the **USE method** (Utilization, Saturation, and Errors) to track:
   * CPU / RAM metrics
   * Disk Input/Output & Capacity
   * Network throughput
   * HTTP request rates on the Nginx web servers
   * Added operational thresholds and alerting triggers directly onto the graphs.

![zabbix](materials/zabbix/02.png)

---

### Centralized Logging (Elastic Stack)

1. Deployed a dedicated VM for **Elasticsearch**. The service was deployed as a Docker container:

![elasticsearch](materials/elasticsearch/01.png)

2. Installed **Filebeat** on the web server VMs. Configured it to harvest Nginx access.log and error.log files and ship them directly to Elasticsearch:

#### Filebeat Inputs Configuration:

```yaml
filebeat.inputs:
- type: filestream
  id: nginx-logs
  paths:
    - /var/log/nginx/*.log
  fields:
    log_source: nginx-docker-host
  tags: ["nginx-logs", "nginx"]
```

* `filebeat.inputs`: This block configures the log collection process.
* `type: filestream`: This option handles reading log files as a stream of data.
* `paths: ["/var/log/nginx/*.log"]`: This line specifies which files Filebeat should monitor and read. In this case, it targets all files with the <b>.log</b> extension located inside the <b>/var/log/nginx/</b> directory.
* `fields: {log_source: nginx-docker-host}`: Adds custom fields with additional metadata (such as the source hostname) to the output, making it easier to filter logs in Kibana.
* `tags: ["nginx-logs", "nginx"]`: These tags will be appended to every collected log event for easier indexing and downstream processing.

#### Elasticsearch Output Configuration:

```yaml
output.elasticsearch:
  hosts: ["http://{{ hostvars['elasticsearch-vm']['ansible_host'] }}:9200"]
```

* `output.elasticsearch`: This block is responsible for routing and sending the collected logs directly to Elasticsearch.
* `hosts: ["http://{{ hostvars['elasticsearch-vm']['ansible_host'] }}:9200"]`: This parameter specifies the destination endpoint where the logs should be shipped. It dynamically fetches the target IP/host of the Elasticsearch VM using Ansible variables.

3. Deployed a dedicated VM for **Kibana** utilizing an official Docker container image.

![kibana](materials/kibana/01.png)

4. Configured the connection between Kibana and Elasticsearch. An environment variable was used to explicitly define the Elasticsearch endpoint URL for Kibana.
   * **Access Credentials:**
     * Web Site: http://51.250.88.31:5601/

```yamls
ELASTICSEARCH_HOSTS: "http://{{ hostvars[groups['elasticsearch'][0]]['ansible_host'] }}:9200"
```

![Web-Site:](materials/kibana/02.png)

---

### Network & Security Architecture

1. Deployed a single Virtual Private Cloud (VPC). Isolated the Web and Elasticsearch servers inside private subnets. Placed the Zabbix, Kibana, and Application Load Balancer instances within the public subnet.

![Network](materials/network/01.png)

2. Configured strict Network Security Groups (SGs) to restrict inbound traffic only to the required ports. Deployed a public-facing Bastion host/VM with all ports closed except for SSH access.

![bastion](materials/bastion/01.png)

---

### Backup Management

![bastion](materials/snapshots/01.png)