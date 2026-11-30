output "topic_arn" {
  description = "Publishers send messages here."
  value       = aws_sns_topic.events.arn
}

output "queue_urls" {
  description = "One queue per subscriber; consumers poll these."
  value       = { for name, queue in aws_sqs_queue.subscriber : name => queue.url }
}
