#------------------------------- Network (VPC, Subnets, Security Groups, Bastion Host) ----------------------------------

# Creating a VPC
resource "yandex_vpc_network" "main" {
  name = "main-vpc"
}

# Creating a NAT gateway for internet access
resource "yandex_vpc_gateway" "nat_gateway" {
  name = "main-nat-gateway"
  shared_egress_gateway {}
}

# Route table
resource "yandex_vpc_route_table" "route_table" {
  network_id = yandex_vpc_network.main.id

  static_route {
    destination_prefix = "0.0.0.0/0"
    gateway_id         = yandex_vpc_gateway.nat_gateway.id
  }
}

# Public subnet in zone A (for Kibana, Zabbix, ALB, Bastion)
resource "yandex_vpc_subnet" "public_subnet" {
  name           = "public-subnet"
  zone           = var.yc_default_zone
  network_id     = yandex_vpc_network.main.id
  v4_cidr_blocks = [var.public_subnet_cidr]
  route_table_id = yandex_vpc_route_table.route_table.id
}

# Public subnet in zone B
resource "yandex_vpc_subnet" "public_subnet_b" {
  name           = "public-subnet-b"
  zone           = var.yc_default_zone_b
  network_id     = yandex_vpc_network.main.id
  v4_cidr_blocks = [var.public_subnet_cidr_b]
  route_table_id = yandex_vpc_route_table.route_table.id
}

# Private subnet in zone A (for Web Server 1, Elasticsearch)
resource "yandex_vpc_subnet" "private_subnet_a" {
  name           = "private-subnet-a"
  zone           = var.yc_default_zone
  network_id     = yandex_vpc_network.main.id
  v4_cidr_blocks = [var.private_subnet_cidr_a]
  route_table_id = yandex_vpc_route_table.route_table.id
}

# Private subnet in zone B (for Web Server 2)
resource "yandex_vpc_subnet" "private_subnet_b" {
  name           = "private-subnet-b"
  zone           = var.yc_default_zone_b
  network_id     = yandex_vpc_network.main.id
  v4_cidr_blocks = [var.private_subnet_cidr_b]
  depends_on     = [yandex_vpc_subnet.private_subnet_a]
  route_table_id = yandex_vpc_route_table.route_table.id
}

# Security Group for Bastion Host
resource "yandex_vpc_security_group" "bastion_sg" {
  name        = "bastion-sg"
  description = "Security group for Bastion Host"
  network_id  = yandex_vpc_network.main.id

  ingress {
    protocol          = "TCP"
    description       = "Allow SSH from anywhere"
    v4_cidr_blocks    = ["0.0.0.0/0"]
    port              = 22
  }
  egress {
    protocol          = "ANY"
    description       = "Allow all outgoing traffic"
    v4_cidr_blocks    = ["0.0.0.0/0"]
    from_port         = 0
    to_port           = 65535
  }
}

# Security Group for Application Load Balancer (ALB)
resource "yandex_vpc_security_group" "alb_sg" {
  name        = "alb-security-group"
  description = "Security group for Application Load Balancer"
  network_id  = yandex_vpc_network.main.id

  # Inbound traffic to ALB: allow HTTP/HTTPS from the internet
  ingress {
    protocol          = "TCP"
    description       = "Allow HTTP from internet"
    v4_cidr_blocks    = ["0.0.0.0/0"]
    port              = 80
  }
  ingress {
    protocol          = "TCP"
    description       = "Allow HTTPS from internet"
    v4_cidr_blocks    = ["0.0.0.0/0"]
    port              = 443
  }
  # Special rule to allow Yandex Cloud internal health checks for the load balancer
  ingress {
    protocol          = "ANY"
    description       = "Health checks"
    v4_cidr_blocks    = ["0.0.0.0/0"]
    predefined_target = "load_balancer_healthchecks"
  }
  # Outbound HTTP traffic from ALB to backends (VMs) in subnet A
  egress {
    protocol          = "TCP"
    description       = "Allow HTTP to web-server-1 subnet"
    v4_cidr_blocks    = [yandex_vpc_subnet.private_subnet_a.v4_cidr_blocks[0]]
    from_port         = 80
    to_port           = 80
  }
  # Outbound HTTP traffic from ALB to backends (VMs) in subnet B
  egress {
    protocol          = "TCP"
    description       = "Allow HTTP to web-server-2 subnet"
    v4_cidr_blocks    = [yandex_vpc_subnet.private_subnet_b.v4_cidr_blocks[0]]
    from_port         = 80
    to_port           = 80
  }
  # Outbound HTTPS traffic from ALB to backends (VMs) in subnet A
  egress {
    protocol          = "TCP"
    description       = "Allow HTTPS to web-server-1 subnet"
    v4_cidr_blocks    = [yandex_vpc_subnet.private_subnet_a.v4_cidr_blocks[0]]
    from_port         = 443
    to_port           = 443
  }
  # Outbound HTTPS traffic from ALB to backends (VMs) in subnet B
  egress {
    protocol          = "TCP"
    description       = "Allow HTTPS to web-server-2 subnet"
    v4_cidr_blocks    = [yandex_vpc_subnet.private_subnet_b.v4_cidr_blocks[0]]
    from_port         = 443
    to_port           = 443
  }
}

# Security Group for Web Servers
resource "yandex_vpc_security_group" "web_sg" {
  name        = "web-sg"
  description = "Security group for Web Servers"
  network_id  = yandex_vpc_network.main.id

  # Allow inbound SSH from Bastion Host
  ingress {
    protocol          = "TCP"
    description       = "Allow SSH from Bastion Host"
    security_group_id = yandex_vpc_security_group.bastion_sg.id
    port              = 22
  }
  # Allow inbound HTTP traffic from ALB
  ingress {
    protocol          = "TCP"
    description       = "Allow HTTP from ALB"
    security_group_id = yandex_vpc_security_group.alb_sg.id
    port              = 80
  }
  # Allow inbound HTTPS traffic from ALB
  ingress {
    protocol          = "TCP"
    description       = "Allow HTTPS from ALB"
    security_group_id = yandex_vpc_security_group.alb_sg.id
    port              = 443
  }
  # Inbound traffic from Zabbix Server for metrics collection
  ingress {
    protocol          = "TCP"
    description       = "Allow Zabbix Server to get metrics"
    security_group_id = yandex_vpc_security_group.zabbix_sg.id
    port              = 10050
  }
  egress {
    protocol          = "TCP"
    description       = "Send Filebeat logs to Elasticsearch subnet"
    v4_cidr_blocks    = [yandex_vpc_subnet.private_subnet_a.v4_cidr_blocks[0]]
    port              = 5044
  }
  # Outbound traffic for package installation
  egress {
    protocol          = "ANY"
    description       = "Allow all outgoing traffic"
    v4_cidr_blocks    = ["0.0.0.0/0"]
    from_port         = 0
    to_port           = 65535
  }
}

# Security Group for Zabbix
resource "yandex_vpc_security_group" "zabbix_sg" {
  name        = "zabbix-sg"
  description = "Security group for Zabbix VM"
  network_id  = yandex_vpc_network.main.id

  ingress {
    protocol          = "TCP"
    description       = "Allow SSH from Bastion Host"
    security_group_id = yandex_vpc_security_group.bastion_sg.id
    port              = 22
  }
  ingress {
    protocol       = "TCP"
    description       = "Allow HTTP access for Zabbix UI"
    v4_cidr_blocks = ["0.0.0.0/0"]
    port           = 8080
  }
  # Inbound traffic from agents (active checks)
  ingress {
    protocol          = "TCP"
    description       = "Allow Zabbix Agents for Active Checks"
    v4_cidr_blocks    = [
      yandex_vpc_subnet.public_subnet.v4_cidr_blocks[0],
      yandex_vpc_subnet.public_subnet_b.v4_cidr_blocks[0],
      yandex_vpc_subnet.private_subnet_a.v4_cidr_blocks[0],
      yandex_vpc_subnet.private_subnet_b.v4_cidr_blocks[0]
    ]
    port              = 10051
  }
  # Outbound traffic from Zabbix Server to agents (passive checks)
  egress {
    protocol          = "TCP"
    description       = "Allow Zabbix Server to get metrics from web"
    v4_cidr_blocks    = [yandex_vpc_subnet.private_subnet_a.v4_cidr_blocks[0], yandex_vpc_subnet.private_subnet_b.v4_cidr_blocks[0]]
    port              = 10050
  }
  egress {
    protocol          = "TCP"
    description       = "Allow Zabbix Server to get metrics from elasticsearch"
    v4_cidr_blocks    = [yandex_vpc_subnet.private_subnet_a.v4_cidr_blocks[0]]
    port              = 10050
  }
  egress {
    protocol          = "TCP"
    description       = "Allow Zabbix Server to get metrics from kibana"
    v4_cidr_blocks    = [yandex_vpc_subnet.public_subnet.v4_cidr_blocks[0], yandex_vpc_subnet.public_subnet_b.v4_cidr_blocks[0]]
    port              = 10050
  }
  # Outbound traffic for package installation
  egress {
    protocol          = "ANY"
    description       = "Allow all outgoing traffic"
    v4_cidr_blocks    = ["0.0.0.0/0"]
    from_port         = 0
    to_port           = 65535
  }
}

# Security Group for Elasticsearch
resource "yandex_vpc_security_group" "elasticsearch_sg" {
  name        = "elasticsearch-sg"
  description = "Security group for Elasticsearch VM"
  network_id  = yandex_vpc_network.main.id

  ingress {
    protocol          = "TCP"
    description       = "Allow SSH from Bastion Host"
    security_group_id = yandex_vpc_security_group.bastion_sg.id
    port              = 22
  }
  ingress {
    protocol          = "TCP"
    description       = "Allow Kibana to access Elasticsearch"
    security_group_id = yandex_vpc_security_group.kibana_sg.id
    port              = 9200
  }
  ingress {
    protocol          = "TCP"
    description       = "Allow Web to access Elasticsearch"
    security_group_id = yandex_vpc_security_group.web_sg.id
    port              = 9200
  }
  ingress {
    protocol          = "TCP"
    description       = "Allow Filebeat to send logs to Elasticsearch"
    security_group_id = yandex_vpc_security_group.web_sg.id
    port              = 5044
  }
  # Inbound traffic from Zabbix Server for metrics collection
  ingress {
    protocol          = "TCP"
    description       = "Allow Zabbix Server to get metrics"
    security_group_id = yandex_vpc_security_group.zabbix_sg.id
    port              = 10050
  }
  # Outbound traffic for package installation
  egress {
    protocol          = "ANY"
    description       = "Allow all outgoing traffic"
    v4_cidr_blocks    = ["0.0.0.0/0"]
    from_port         = 0
    to_port           = 65535
  }
}

# Security Group for Kibana
resource "yandex_vpc_security_group" "kibana_sg" {
  name        = "kibana-sg"
  description = "Security group for Kibana VM"
  network_id  = yandex_vpc_network.main.id

  ingress {
    protocol          = "TCP"
    description       = "Allow SSH from Bastion Host"
    security_group_id = yandex_vpc_security_group.bastion_sg.id
    port              = 22
  }
  ingress {
    protocol          = "TCP"
    description       = "Allow HTTP access to Kibana from anywhere"
    v4_cidr_blocks    = ["0.0.0.0/0"]
    port              = 5601
  }
  # Inbound traffic from Zabbix Server for metrics collection
  ingress {
    protocol          = "TCP"
    description       = "Allow Zabbix Server to get metrics"
    security_group_id = yandex_vpc_security_group.zabbix_sg.id
    port              = 10050
  }
  # Outbound traffic for package installation
  egress {
    protocol          = "ANY"
    description       = "Allow all outgoing traffic"
    v4_cidr_blocks    = ["0.0.0.0/0"]
    from_port         = 0
    to_port           = 65535
  }
}